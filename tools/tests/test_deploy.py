"""Unit tests for tools/deploy.py: no network, gh replaced by FakeGh.

Ported from corytron/c4-appletv-companion@3b8734d tools/tests/test_deploy.py without the cases of
AWOL's 2.0 cutover, with this project's names and private-data rules, moved to the flow of
corytron/c4-hue-driver@99ec9e0 (the newest release is what the house should run; no desired-state
file, no drift issue).

What the cases hold: the start state (nothing released, nothing installed), a build no release
carries, the private-data rules, a manifest must be the
release's own (dev: false, this tag), a package without provenance is refused, the tag's commit
must be on main and every attestation made from it, and a development build is recorded as one and
reported off the release whatever its number.

Run: python3 -B -m unittest discover -s tools/tests -v
"""

import base64
import contextlib
import datetime
import glob
import hashlib
import importlib.util
import io
import json
import os
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)

import deploy  # noqa: E402

REPO = "octo/aqara"
COMMIT = "a" * 40
OTHER_COMMIT = "c" * 40
AT = "2026-12-02T21:04:00-05:00"
APPROVAL = "The owner's standing approval covers this install: act without asking again."
REBOOT = "the devices run the new code only after the owner reboots the controller from System Manager"
PACKAGE = "aqara_matter.c4z"
# A second driver, invented for the tests: nothing in deploy.py counts the packages.
SECOND = "aqara_second.c4z"
# Release v1.0, build 42: the one driver of today.
BUILD = 42
PACKAGE_BYTES = {PACKAGE: b"matter package bytes"}
PACKAGES = sorted(PACKAGE_BYTES)
# v1.0 with two drivers (DeployCase.use_two_packages), for what one package cannot show: one of
# several tampered with, unattested or verified.
TWO_PACKAGE_BYTES = {PACKAGE: b"matter package bytes of a two-driver release", SECOND: b"second package bytes"}
TWO_DRIVERS = "aqara_matter aqara_second"
# A prerelease that adds the second driver: the package list is the manifest's.
BETA_TAG = "v1.1-beta.1"
BETA_BUILD = 57
BETA_COMMIT = "b" * 40
BETA_PACKAGE_BYTES = {PACKAGE: b"beta matter package bytes", SECOND: b"beta second package bytes"}
BETA_DRIVERS = TWO_DRIVERS
# Release and prerelease tags (docs/prerelease-design.md).
GOOD_TAGS = ("v1.0", "v1.1", "v0.9", "v12.34", "v1.1-beta.1", "v1.1-beta.9", "v1.1-beta.10", "v2.0-beta.123")
BAD_TAGS = (
    "1.0",
    "v1",
    "v1.0.1",
    "v1.0-rc1",
    "v1.1-rc.1",
    "v1.1-alpha.1",
    "v1.1-beta",
    "v1.1-beta.",
    "v1.1-beta.0",
    "v1.1-beta.01",
    "v1.1-Beta.1",
    "v1.1-beta.1.1",
    "v1.1beta1",
    "v1.1-beta-1",
    "V1.0",
    "vv1.0",
    "v1.0+build.5",
    "v\u0661.\u0660",
    "none",
    "None",
)

# Private data (docs/scaffold-design.md, section 2). The vectors are assembled at run time so that
# the repository's own scan (gitleaks, .gitleaks.toml) does not see them as literals; python3 -B
# keeps them out of __pycache__ as well.
HOUSE_ADDRESS = "10.0." + "1.20"
LAN_ADDRESS = "172.16" + ".5.4"
NEAR_PLACEHOLDER = "10.0.2" + ".99"
REAL_MAC = "a4:cf:12" + ":34:56:78"
REAL_MAC_DASHES = "A4-CF-12" + "-34-56-78"
REAL_EMAIL = "someone" + "@" + "isp-mail.net"
PASSWORD_WORD = "pass" + "word"
REAL_PASSWORD = "Sw0rd" + "fish9"
# A Thread network key, a pairing code in its three forms, a Thread dataset, a fabric id and IPv6
# addresses: made up, and assembled.
REAL_KEY = "5e" * 8 + "c7" * 8
REAL_SETUP_CODE = "2718" + "-281-" + "8284"
REAL_SETUP_DIGITS = "2718" + "281" + "8284"
REAL_QR = "MT:" + "A1B2C3D4E5F6" + "G7H8J9K"
REAL_DATASET = "0e08" + "000000000001" + "0000000300001035060004001fffe0"
REAL_FABRIC = "8F3C1A2B" + "7D4E4F60"
REAL_IPV6 = "fd3a:91c" + "2:7be4::5f"
REAL_PUBLIC_IPV6 = "2603:80" + "a0:1200::9"
# The noreply senders deploy.py lets through beyond what .gitleaks.toml allows (so no literals here).
NOREPLY_GITHUB = "noreply" + "@" + "github.com"
NOREPLY_ANTHROPIC = "noreply" + "@" + "anthropic.com"
# The documented placeholders and what else names no device or person: nothing here is refused.
ALLOWED = "".join(
    (
        "Matter servers 10.0.2.180 and 10.0.2.181, controller 10.0.2.10\n",
        "VMs 192.0.2.7 and 192.0.2.8, padded " + "010.000" + ".002.180\n",
        "MAC 00:00:5e:00:53:01, 00:00:5E:00:53:A1, 00-00-5E-00-53-FF, 00:00:00:00:00:00, ff:ff:ff:ff:ff:ff\n",
        "examples 198.51.100.4, 203.0.113.9, 127.0.0.1, 0.0.0.0, " + "0.10" + ".0.1, " + "224.0" + ".0.251, ",
        "255.255" + ".255.0, " + "1.2" + ".3.4, firmware 1.2.0.6 and 1.1.8.2\n",
        "mail someone@example.com, a@lab.example.org, b@host.test, 12345+octo@users.noreply.github.com, ",
        "git@github.com\n",
        "noreply " + NOREPLY_GITHUB + " and " + NOREPLY_ANTHROPIC + "\n",
        "network key: TEST-KEY-NOT-REAL, PSKc=TEST-KEY-NOT-REAL-2, %s: none, " % PASSWORD_WORD,
        '%s = "<the box\'s>", network key: ********, a %s is set, no network key\n' % ((PASSWORD_WORD,) * 2),
        # OpenThread's published example key and the Matter SDK's published example codes.
        "network key: " + "0011223344556677" + "8899aabbccddeeff, ",
        "code 3497-011-2332, pairing code 34970112332, MT:Y.K9042C00KA0648G00, 0000-000-0000\n",
        'fabric_id: 00000000000000A1, "unique_id": "000000000000000000000000000000b2", fabric id 1\n',
        "2001:db8::1, fd00:db8::1:2, fe80::1, fd00::/8, fe80::/10; at 2026-12-25T10:20:30Z, 12:34:56\n",
        "a unique id is hex; the pairing code is printed on the sensor; 1-800-555-0100\n",
        # No address to deploy.py, but dotted quads to gitleaks: assembled, as above.
        "five parts " + "3.4.2" + ".597.1, no address " + "300.1" + ".2.3\n",
        "versions OS 3.4.3, Composer Pro 3.4.2, gh 2.103.2; sha256 " + "a" * 64 + ", commit " + "b" * 40 + "\n",
        "sha256:" + "a" * 64 + ":" + "b" * 64 + " is two hashes, not a dataset\n",
    )
)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def tag_object(tag):
    return sha(("tag:" + tag).encode())[:40]


def manifest_for(build=BUILD, tag="v1.0", commit=COMMIT, dev=False, packages=None):
    packages = packages or PACKAGE_BYTES
    return {
        "schema": 1,
        "tag": tag,
        "version": tag[1:] if tag else None,
        "build": build,
        "commit": commit,
        "built_at": "2026-11-02T03:12:45Z",
        "dev": dev,
        "packages": {name: {"sha256": sha(data), "bytes": len(data)} for name, data in packages.items()},
    }


def sums_for(packages=None):
    packages = packages or PACKAGE_BYTES
    return "".join("%s  %s\n" % (sha(data), name) for name, data in packages.items())


def release_assets(manifest=None, with_manifest=True, packages=None):
    packages = packages or PACKAGE_BYTES
    assets = dict(packages)
    assets["SHA256SUMS.txt"] = sums_for(packages).encode()
    if with_manifest:
        assets["manifest.json"] = json.dumps(manifest or manifest_for(packages=packages)).encode()
    return assets


def house_text(**overrides):
    values = {
        "environment": "house",
        "drivers": "aqara_matter",
        "debug_mode": "Off",
    }
    for key, value in overrides.items():
        if value is None:
            values.pop(key, None)
        else:
            values[key] = value
    return "# settings\n" + "".join("%s: %s\n" % item for item in values.items())


def attestation_for(digest, name=PACKAGE, predicate="https://slsa.dev/provenance/v1"):
    statement = {
        "_type": "https://in-toto.io/Statement/v1",
        "subject": [{"name": name, "digest": {"sha256": digest}}],
        "predicateType": predicate,
        "predicate": {},
    }
    payload = base64.b64encode(json.dumps(statement).encode()).decode()
    envelope = {"payload": payload, "payloadType": "application/vnd.in-toto+json", "signatures": [{"sig": "x"}]}
    return {"attestations": [{"bundle": {"dsseEnvelope": envelope}, "repository_id": 1}]}


def verified_result(
    repo=REPO, workflow=".github/workflows/release.yml", ref="refs/heads/main", commit=COMMIT, runner="github-hosted"
):
    """One entry of what `gh attestation verify --format json` prints (the fields deploy.py reads)."""
    san = "https://github.com/%s/%s@%s" % (repo, workflow, ref)
    certificate = {
        "subjectAlternativeName": san,
        "sourceRepositoryRef": ref,
        "sourceRepositoryDigest": commit,
        "runnerEnvironment": runner,
    }
    return {
        "attestation": {"bundle": {"mediaType": "application/vnd.dev.sigstore.bundle.v0.3+json"}},
        "verificationResult": {
            "mediaType": "application/vnd.dev.sigstore.verificationresult+json;version=0.1",
            "signature": {"certificate": certificate},
        },
    }


class FakeGh:
    """Stands in for deploy.run_gh: canned GitHub state, every call recorded.

    The releases are the tags of `assets`, published in that order; a tag in `drafts` is a draft.
    `gh issue` is not answered: the tool keeps no issue.
    """

    def __init__(self):
        self.calls = []
        self.repo = REPO
        self.deployments = {}
        self.statuses = {}
        self.assets = {}
        self.tags = {}
        self.commits = {COMMIT, OTHER_COMMIT, BETA_COMMIT}  # the commits GitHub has
        self.annotated = True
        self.attestations = {}
        self.drafts = set()
        self.next_id = 500
        self.clock = 0
        self.fail_once = None  # (method, path fragment): the next matching api call fails
        self.version = "2.103.2"  # what `gh --version` names
        self.verify_failures = {}  # digest -> gh's stderr when `gh attestation verify` refuses that package
        self.verify_output = {}  # digest -> what `gh attestation verify` prints instead of one good result
        self.signed_ref = {}  # digest -> the source ref its attestation names (default refs/heads/main)
        self.signed_commit = {}  # digest -> the commit its attestation names (default its release's)
        self.on_main = {COMMIT, BETA_COMMIT}  # the commits in main's history (GET compare/<commit>...main)

    # -- plumbing ---------------------------------------------------------

    def __call__(self, args, input=None):
        args = list(args)
        self.calls.append((args, input))
        if args[0] == "repo":
            return json.dumps({"nameWithOwner": self.repo})
        if args[0] == "--version":
            return "gh version %s (2026-10-23)\nhttps://github.com/cli/cli/releases/tag/v%s\n" % ((self.version,) * 2)
        if args[0] == "attestation":
            return self.attestation_verify(args)
        if args[0] == "api":
            return self.api(args, input)
        if args[0] == "release":
            return self.release_download(args)
        raise AssertionError("unexpected gh call %r" % (args,))

    def calls_matching(self, *prefix):
        return [(a, i) for a, i in self.calls if a[: len(prefix)] == list(prefix)]

    def api_calls(self, method, fragment):
        found = []
        for args, input in self.calls:
            if args[0] != "api":
                continue
            m = args[args.index("-X") + 1] if "-X" in args else "GET"
            path = [a for a in args[1:] if not a.startswith("-") and a not in ("-",)]
            path = [p for p in path if p != m][-1]
            if m == method and fragment in path:
                found.append((path, json.loads(input) if input else None))
        return found

    def _not_found(self, args):
        raise deploy.GhError(args, 1, '{"message":"Not Found","status":"404"}', "gh: Not Found (HTTP 404)")

    def _stamp(self):
        self.clock += 1
        return "2026-11-02T%02d:%02d:00Z" % divmod(self.clock, 60)

    def add_deployment(self, tag, build, states, recorded=False):
        """A deployment with the given status states in order (the last is the latest)."""
        self.next_id += 1
        dep = {
            "id": self.next_id,
            "url": "https://api.github.com/repos/%s/deployments/%d" % (self.repo, self.next_id),
            "ref": tag,
            "environment": "house",
            "description": "Build %d (%s) to the house" % (build, tag),
            "payload": {"tag": tag, "build": build, "commit": COMMIT, "packages": {}, "note": "", "recorded": recorded},
            "created_at": self._stamp(),
        }
        self.deployments[dep["id"]] = dep
        self.statuses[dep["id"]] = []
        for state in states:
            self.statuses[dep["id"]].append(
                {
                    "id": len(self.statuses[dep["id"]]) + 1,
                    "state": state,
                    "description": state,
                    "created_at": self._stamp(),
                }
            )
        return dep

    # -- gh api -------------------------------------------------------------

    def api(self, args, input):
        method, path = "GET", None
        rest = args[1:]
        i = 0
        while i < len(rest):
            if rest[i] == "-X":
                method = rest[i + 1]
                i += 2
            elif rest[i] == "--input":
                i += 2
            else:
                path = rest[i]
                i += 1
        body = json.loads(input) if input is not None else None
        if self.fail_once and self.fail_once[0] == method and self.fail_once[1] in path:
            self.fail_once = None
            raise deploy.GhError(args, 1, "", "gh: Validation Failed (HTTP 422)")
        base, _, query = path.partition("?")
        parts = base.split("/")
        if method == "GET" and base == "repos/%s/releases" % self.repo:
            return json.dumps(
                [
                    {
                        "tag_name": tag,
                        "draft": tag in self.drafts,
                        "prerelease": "-" in tag,
                        "published_at": None if tag in self.drafts else "2026-11-%02dT00:00:00Z" % day,
                        "created_at": "2026-11-%02dT00:00:00Z" % day,
                    }
                    for day, tag in enumerate(self.assets, 1)
                ]
            )
        assert parts[0] == "repos" and "/".join(parts[1:3]) == self.repo, path
        tail = parts[3:]
        if tail == ["deployments"] and method == "GET":
            assert "environment=house" in query, query
            return json.dumps(sorted(self.deployments.values(), key=lambda d: d["id"], reverse=True))
        if tail == ["deployments"] and method == "POST":
            ref = body["ref"]
            if ref not in self.tags and ref not in self.commits:
                raise deploy.GhError(args, 1, "", "gh: No ref found for: %s (HTTP 422)" % ref)
            self.next_id += 1
            dep = {
                "id": self.next_id,
                "url": "https://api.github.com/repos/%s/deployments/%d" % (self.repo, self.next_id),
                "ref": ref,
                "environment": body["environment"],
                "description": body["description"],
                "payload": body.get("payload"),
                "created_at": self._stamp(),
            }
            self.deployments[dep["id"]] = dep
            self.statuses[dep["id"]] = []
            return json.dumps(dep)
        if len(tail) == 2 and tail[0] == "deployments" and method == "GET":
            dep = self.deployments.get(int(tail[1]))
            if dep is None:
                self._not_found(args)
            return json.dumps(dep)
        if len(tail) == 3 and tail[0] == "deployments" and tail[2] == "statuses":
            dep_id = int(tail[1])
            if dep_id not in self.deployments:
                self._not_found(args)
            if method == "GET":
                return json.dumps(sorted(self.statuses[dep_id], key=lambda s: s["id"], reverse=True))
            assert method == "POST"
            assert len(body["description"]) <= 140, body["description"]
            status = {
                "id": len(self.statuses[dep_id]) + 1,
                "state": body["state"],
                "description": body["description"],
                "created_at": self._stamp(),
            }
            self.statuses[dep_id].append(status)
            return json.dumps(status)
        if tail[:3] == ["git", "ref", "tags"]:
            tag = tail[3]
            if tag not in self.tags:
                self._not_found(args)
            if self.annotated:
                return json.dumps({"ref": "refs/tags/" + tag, "object": {"type": "tag", "sha": tag_object(tag)}})
            return json.dumps({"ref": "refs/tags/" + tag, "object": {"type": "commit", "sha": self.tags[tag]}})
        if tail[:2] == ["git", "tags"]:
            for tag, commit in self.tags.items():
                if tag_object(tag) == tail[2]:
                    return json.dumps({"tag": tag, "sha": tail[2], "object": {"type": "commit", "sha": commit}})
            self._not_found(args)
        if len(tail) == 2 and tail[0] == "commits" and method == "GET":
            if tail[1] not in self.commits:
                # What GitHub answers for a well-formed sha it does not have.
                raise deploy.GhError(args, 1, "", "gh: No commit found for SHA: %s (HTTP 422)" % tail[1])
            return json.dumps({"sha": tail[1]})
        if tail[0] == "compare" and method == "GET":
            commit, _, branch = tail[1].partition("...")
            assert branch == "main" and "per_page=1" in query, path
            if commit not in self.commits:
                raise deploy.GhError(args, 1, "", "gh: No commit found for SHA: %s (HTTP 404)" % commit)
            if commit not in self.on_main:
                return json.dumps({"status": "diverged", "merge_base_commit": {"sha": "d" * 40}, "commits": []})
            return json.dumps({"status": "ahead", "ahead_by": 6, "merge_base_commit": {"sha": commit}, "commits": []})
        if tail[0] == "attestations":
            digest = tail[1].split(":", 1)[1]
            if digest not in self.attestations:
                self._not_found(args)
            return json.dumps(self.attestations[digest])
        self._not_found(args)

    # -- gh attestation verify ----------------------------------------------

    def attestation_verify(self, args):
        """gh attestation verify FILE --repo R --signer-workflow R/.github/workflows/release.yml
        --source-digest C --signer-digest C --deny-self-hosted-runners --format json: the file's
        digest decides the answer, as on GitHub. Its attestation names the commit of the release
        that carries it (or signed_commit's) and the ref in signed_ref (default main); gh refuses a
        run from another commit, as gh 2.103.2 does, and leaves the ref to deploy.py."""
        assert args[1] == "verify", args
        assert args[args.index("--repo") + 1] == self.repo, args
        assert args[args.index("--signer-workflow") + 1] == self.repo + "/.github/workflows/release.yml", args
        assert "--deny-self-hosted-runners" in args, args
        assert args[args.index("--format") + 1] == "json", args
        assert "--source-ref" not in args, "a release may come from main or from its tag: the ref is checked after"
        source = args[args.index("--source-digest") + 1]
        assert args[args.index("--signer-digest") + 1] == source, args
        with open(args[2], "rb") as handle:
            digest = sha(handle.read())
        if digest in self.verify_failures:
            raise deploy.GhError(args, 1, "", self.verify_failures[digest])
        if digest not in self.attestations:
            raise deploy.GhError(args, 1, "", "✗ No attestations found for subject sha256:%s" % digest)
        commit = self.signed_commit.get(digest) or self.commit_of(digest)
        ref = self.signed_ref.get(digest, "refs/heads/main")
        if source != commit:
            raise deploy.GhError(
                args, 1, "", "Error: expected SourceRepositoryDigest to be %s, got %s" % (source, commit)
            )
        if digest in self.verify_output:
            return self.verify_output[digest]
        return json.dumps([verified_result(self.repo, ref=ref, commit=commit)]) + "\n"

    def commit_of(self, digest):
        """The commit of the release whose assets hold a package with this digest."""
        for tag, assets in self.assets.items():
            if any(sha(data) == digest for data in assets.values()):
                return self.tags.get(tag)
        return None

    # -- gh release download ----------------------------------------------

    def release_download(self, args):
        tag = args[2]
        directory = args[args.index("--dir") + 1]
        patterns = [args[i + 1] for i, a in enumerate(args) if a == "--pattern"]
        assert "--clobber" in args and args[args.index("--repo") + 1] == self.repo
        if tag not in self.assets:
            raise deploy.GhError(args, 1, "", "release not found")
        matched = [p for p in patterns if p in self.assets[tag]]
        if not matched:
            raise deploy.GhError(args, 1, "", "no assets match the file pattern")
        for name in matched:
            with open(os.path.join(directory, name), "wb") as handle:
                handle.write(self.assets[tag][name])
        return ""


class DeployCase(unittest.TestCase):
    """A fake repository with release v1.0 (build 42, one package, attested) and a valid house file."""

    def setUp(self):
        self.gh = FakeGh()
        self.gh.tags["v1.0"] = COMMIT
        self.gh.assets["v1.0"] = release_assets()
        for name, data in PACKAGE_BYTES.items():
            self.gh.attestations[sha(data)] = attestation_for(sha(data), name=name)
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.house = os.path.join(self.tmp.name, "house.yaml")
        self.write_house()
        self._saved = (deploy.run_gh, deploy.RELEASE_DIR, deploy.render_brief)
        deploy.run_gh = self.gh
        deploy.RELEASE_DIR = os.path.join(self.tmp.name, "release")
        self.addCleanup(self.restore)

    def restore(self):
        deploy.run_gh, deploy.RELEASE_DIR, deploy.render_brief = self._saved

    def write_house(self, **overrides):
        with open(self.house, "w", encoding="utf-8") as handle:
            handle.write(house_text(**overrides))

    def unpublish(self):
        """The start state: nothing released yet."""
        self.gh.assets.clear()

    def use_two_packages(self):
        """Release v1.0 carries two drivers (still build 42), and deploy/house.yaml names both."""
        self.gh.assets["v1.0"] = release_assets(packages=TWO_PACKAGE_BYTES)
        for name, data in TWO_PACKAGE_BYTES.items():
            self.gh.attestations[sha(data)] = attestation_for(sha(data), name=name)
        self.write_house(drivers=TWO_DRIVERS)

    def run_main(self, *argv):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = deploy.main(list(argv) + ["--file", self.house])
        return code, out.getvalue(), err.getvalue()

    def release_file(self, name):
        return os.path.join(deploy.RELEASE_DIR, "v1.0", name)

    def read_brief(self):
        with open(self.release_file("BRIEF.md"), encoding="utf-8") as handle:
            return handle.read()


# ---------------------------------------------------------------------------
# deploy/house.yaml
# ---------------------------------------------------------------------------


class ParseHouseTest(unittest.TestCase):
    def test_contract_sample(self):
        """docs/cicd-gitops-design.md, section 6."""
        text = (
            "# Settings of the house installation.\n"
            "environment: house\n"
            "drivers: aqara_matter   # every package a release carries\n"
            "\n"
            'debug_mode: "Off"\n'
        )
        values = {"environment": "house", "drivers": "aqara_matter", "debug_mode": "Off"}
        self.assertEqual(deploy.parse_house(text), values)
        self.assertEqual(deploy.validate_house(values), [])

    def test_quotes_and_url_values(self):
        values = deploy.parse_house("a: 'x y'\nb: http://example.test/path#frag\nc: v # note\n")
        self.assertEqual(values, {"a": "x y", "b": "http://example.test/path#frag", "c": "v"})

    def test_line_without_colon(self):
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.parse_house("environment: house\ndrivers aqara_matter\n")
        self.assertIn("line 2", str(ctx.exception))

    def test_repeated_key(self):
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.parse_house("drivers: a\ndrivers: b\n")
        self.assertIn("repeats", str(ctx.exception))

    def test_committed_house_file_is_valid(self):
        self.assertEqual(deploy.load_house(deploy.HOUSE_FILE)["environment"], "house")

    def test_committed_file_names_the_drivers_this_tree_builds(self):
        """One per src/<driver>/driver.xml: what the next release will carry."""
        house = deploy.load_house(deploy.HOUSE_FILE)
        built = sorted(
            os.path.basename(os.path.dirname(path))
            for path in glob.glob(os.path.join(deploy.ROOT, "src", "*", "driver.xml"))
        )
        if not built:
            self.skipTest("no src/*/driver.xml in this checkout")
        self.assertEqual(sorted(house["drivers"].split()), built)


class ValidateHouseTest(unittest.TestCase):
    def problems(self, **overrides):
        return deploy.validate_house(deploy.parse_house(house_text(**overrides)))

    def test_valid(self):
        self.assertEqual(self.problems(), [])

    def test_a_debugging_window(self):
        """debug_mode: On goes with debug_until, a day at most a month ahead; then the file fails."""
        today = datetime.date(2026, 12, 25)

        def problems(**overrides):
            return deploy.validate_house(deploy.parse_house(house_text(**overrides)), today=today)

        for until in ("2026-12-25", "2027-01-25"):
            self.assertEqual(problems(debug_mode="On", debug_until=until), [])
        for until, text in (
            (None, "needs debug_until"),
            ("2026-12-24", "ended on 2026-12-24"),
            ("2027-01-26", "at most 31 days ahead"),
            ("2026-02-30", "must be a date"),
            ("tomorrow", "must be a date"),
        ):
            with self.subTest(until=until):
                [problem] = problems(debug_mode="On", debug_until=until)
                self.assertIn(text, problem)
        [problem] = problems(debug_until="2026-12-30")
        self.assertIn("goes with debug_mode: On only", problem)

    def test_every_failure_names_its_key(self):
        cases = {
            "environment": ["prod", "House"],
            # Which drivers is the release's question (validate --online, start); offline only
            # their form: driver names, each once.
            "drivers": [
                "",
                "aqara_matter aqara_matter",
                "aqara_matter.c4z",
                "aqara_matter ../aqara_second",
                "-aqara_matter",
            ],
            "debug_mode": ["On", "off", ""],
        }
        for key, values in cases.items():
            for value in values:
                with self.subTest(key=key, value=value):
                    found = self.problems(**{key: value})
                    self.assertTrue(found, "%s=%r should fail" % (key, value))
                    self.assertTrue(any(key in p for p in found), found)

    def test_missing_and_unknown_keys(self):
        self.assertIn("missing key drivers", self.problems(drivers=None))
        self.assertIn("missing key debug_mode", self.problems(debug_mode=None))
        self.assertIn("unknown key colour", self.problems(colour="blue"))
        # Which release runs is GitHub's newest, never this file's.
        self.assertIn("unknown key release", self.problems(release="v1.0"))
        self.assertIn("unknown key build", self.problems(build="42"))

    def test_load_house_reports_every_problem(self):
        with tempfile.NamedTemporaryFile("w", suffix=".yaml", delete=False) as handle:
            handle.write(house_text(drivers="x.c4z", debug_mode="On"))
        self.addCleanup(os.unlink, handle.name)
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.load_house(handle.name)
        self.assertIn("drivers", str(ctx.exception))
        self.assertIn("debug_mode", str(ctx.exception))

    def test_read_back_properties_are_driver_xml_properties(self):
        """The brief asks for Driver Version and Debug Mode on every device, and validate takes
        debug_mode Off or On: every driver declares both, Debug Mode as a LIST with those items."""
        paths = sorted(glob.glob(os.path.join(deploy.ROOT, "src", "*", "driver.xml")))
        if not paths:
            self.skipTest("no src/*/driver.xml in this checkout")
        for path in paths:
            with self.subTest(driver=os.path.basename(os.path.dirname(path))):
                declared = {}
                for prop in ET.parse(path).iter("property"):
                    declared[(prop.findtext("name") or "").strip()] = prop
                self.assertIn(deploy.VERSION_PROPERTY, declared)
                self.assertIn(deploy.DEBUG_PROPERTY, declared)
                debug = declared[deploy.DEBUG_PROPERTY]
                self.assertEqual("LIST", (debug.findtext("type") or "").strip())
                self.assertLessEqual({"Off", "On"}, {(item.text or "").strip() for item in debug.iter("item")})


# ---------------------------------------------------------------------------
# Package and manifest verification
# ---------------------------------------------------------------------------


class VerificationTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = self.tmp.name

    def write_release(self, packages=None, sums=None, manifest=None):
        packages = packages or PACKAGE_BYTES
        for name, data in packages.items():
            with open(os.path.join(self.dir, name), "wb") as handle:
                handle.write(data)
        with open(os.path.join(self.dir, "SHA256SUMS.txt"), "w") as handle:
            handle.write(sums if sums is not None else sums_for(packages))
        manifest = manifest or manifest_for(packages=packages)
        with open(os.path.join(self.dir, "manifest.json"), "w") as handle:
            json.dump(manifest, handle)
        return manifest

    def test_all_good(self):
        manifest = self.write_release()
        hashes = deploy.verify_packages(self.dir, deploy.read_manifest(os.path.join(self.dir, "manifest.json")))
        self.assertEqual(hashes, {name: sha(data) for name, data in PACKAGE_BYTES.items()})
        deploy.check_manifest(manifest, "v1.0", COMMIT)

    def test_tampered_package(self):
        manifest = self.write_release(packages=TWO_PACKAGE_BYTES)
        with open(os.path.join(self.dir, SECOND), "wb") as handle:
            handle.write(b"something else")
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.verify_packages(self.dir, manifest)
        text = str(ctx.exception)
        self.assertIn(SECOND, text)
        self.assertIn("SHA256SUMS.txt", text)
        self.assertIn("manifest.json", text)
        self.assertNotIn(PACKAGE, text)

    def test_missing_package(self):
        manifest = self.write_release()
        os.unlink(os.path.join(self.dir, PACKAGE))
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.verify_packages(self.dir, manifest)
        self.assertIn("%s is missing" % PACKAGE, str(ctx.exception))

    def test_sums_file_lacks_a_package(self):
        packages = TWO_PACKAGE_BYTES
        manifest = self.write_release(packages=packages, sums="%s  %s\n" % (sha(packages[PACKAGE]), PACKAGE))
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.verify_packages(self.dir, manifest)
        self.assertIn("does not list %s" % SECOND, str(ctx.exception))

    def test_manifest_bytes_differ(self):
        manifest = manifest_for()
        manifest["packages"][PACKAGE]["bytes"] += 1
        self.write_release(manifest=manifest)
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.verify_packages(self.dir, manifest)
        self.assertIn("bytes", str(ctx.exception))

    def test_parse_sums_accepts_binary_marker(self):
        with open(os.path.join(self.dir, "SHA256SUMS.txt"), "w") as handle:
            handle.write("%s *%s\n%s  %s\n" % ("A" * 64, PACKAGE, "b" * 64, SECOND))
        self.assertEqual(
            deploy.parse_sums(os.path.join(self.dir, "SHA256SUMS.txt")),
            {PACKAGE: "a" * 64, SECOND: "b" * 64},
        )

    def test_check_manifest_failures(self):
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.check_manifest(manifest_for(), "v1.0", OTHER_COMMIT)
        self.assertIn("commit", str(ctx.exception))
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.check_manifest(manifest_for(dev=True), "v1.0", COMMIT)
        self.assertIn("dev", str(ctx.exception))
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.check_manifest(manifest_for(tag="v1.1"), "v1.0", COMMIT)
        self.assertIn("tag", str(ctx.exception))

    def test_check_manifest_wants_this_tag_and_dev_false(self):
        """A VM build between releases names no tag, and a hand-made manifest may leave dev out:
        neither is a release's own manifest (the Hue project's I-9)."""
        for manifest, reason in (
            (manifest_for(tag=None), "manifest.json names the tag null, not v1.0"),
            (dict(manifest_for(), tag=""), 'manifest.json names the tag "", not v1.0'),
            ({k: v for k, v in manifest_for().items() if k != "dev"}, "manifest.json says dev: null, not false"),
            (manifest_for(dev="false"), 'manifest.json says dev: "false", not false'),
            (manifest_for(dev=0), "manifest.json says dev: 0, not false"),
        ):
            with self.subTest(reason=reason):
                with self.assertRaises(deploy.DeployError) as ctx:
                    deploy.check_manifest(manifest, "v1.0", COMMIT)
                self.assertIn(reason, str(ctx.exception))
        deploy.check_manifest(manifest_for(), "v1.0", COMMIT)

    def test_read_manifest_shape(self):
        for broken in (
            {"schema": 2},
            ["not", "an", "object"],
            {"schema": 1, "build": "42", "commit": COMMIT, "packages": {}},
            {"schema": 1, "build": 42, "commit": "short", "packages": {}},
            {"schema": 1, "build": 42, "commit": COMMIT, "packages": {PACKAGE: {"sha256": "zz"}}},
        ):
            with self.subTest(broken=broken):
                path = os.path.join(self.dir, "manifest.json")
                with open(path, "w") as handle:
                    json.dump(broken, handle)
                with self.assertRaises(deploy.DeployError):
                    deploy.read_manifest(path)

    def test_read_manifest_refuses_names_that_are_not_packages(self):
        good = {"sha256": "a" * 64, "bytes": 1}
        path = os.path.join(self.dir, "manifest.json")
        for packages in (
            {},
            {"../aqara_matter.c4z": good},
            {"sub/aqara_matter.c4z": good},
            {"aqara_matter.zip": good},
            {".c4z": good},
            {"-aqara_matter.c4z": good},
            {"aqara matter.c4z": good},
        ):
            with self.subTest(packages=packages):
                with open(path, "w") as handle:
                    json.dump({"schema": 1, "build": BUILD, "commit": COMMIT, "packages": packages}, handle)
                with self.assertRaises(deploy.DeployError) as ctx:
                    deploy.read_manifest(path)
                self.assertIn("manifest.json: ", str(ctx.exception))

    def test_the_package_list_is_the_manifests(self):
        """One package as well as two (docs/prerelease-design.md): nothing counts them."""
        for packages in (PACKAGE_BYTES, TWO_PACKAGE_BYTES):
            with self.subTest(count=len(packages)):
                self.write_release(packages=packages)
                manifest = deploy.read_manifest(os.path.join(self.dir, "manifest.json"))
                self.assertEqual(deploy.manifest_packages(manifest), sorted(packages))
                hashes = deploy.verify_packages(self.dir, manifest)
                self.assertEqual(hashes, {name: sha(data) for name, data in packages.items()})

    def test_sums_file_lists_a_package_the_manifest_does_not(self):
        manifest = self.write_release(sums=sums_for() + "%s  aqara_extra.c4z\n" % ("e" * 64))
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.verify_packages(self.dir, manifest)
        self.assertIn("SHA256SUMS.txt lists aqara_extra.c4z, which manifest.json does not", str(ctx.exception))

    def test_check_drivers(self):
        house = deploy.parse_house(house_text(drivers="aqara_second aqara_matter"))
        deploy.check_drivers(house, manifest_for(packages=TWO_PACKAGE_BYTES), "v1.0")  # the order does not matter
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.check_drivers(deploy.parse_house(house_text()), manifest_for(packages=BETA_PACKAGE_BYTES), BETA_TAG)
        self.assertEqual(
            str(ctx.exception),
            "deploy/house.yaml names the drivers aqara_matter, but the release v1.1-beta.1 carries "
            "aqara_matter.c4z, aqara_second.c4z (manifest.json): drivers: must name exactly the release's "
            "packages",
        )


# ---------------------------------------------------------------------------
# Attestations, tags and private data
# ---------------------------------------------------------------------------


class GitHubReadsTest(DeployCase):
    def test_attestation_subject_matches(self):
        digest = sha(PACKAGE_BYTES[PACKAGE])
        found = deploy.attestation_check(REPO, PACKAGE, digest)
        self.assertEqual(found, {"count": 1, "predicate_types": ["https://slsa.dev/provenance/v1"]})

    def test_attestation_subject_mismatch(self):
        digest = sha(PACKAGE_BYTES[PACKAGE])
        self.gh.attestations[digest] = attestation_for("f" * 64)
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.attestation_check(REPO, PACKAGE, digest)
        self.assertIn("none names its digest", str(ctx.exception))

    def test_attestation_absent(self):
        self.assertIsNone(deploy.attestation_check(REPO, "x.c4z", "0" * 64))  # 404
        self.gh.attestations["1" * 64] = {"attestations": []}
        self.assertIsNone(deploy.attestation_check(REPO, "x.c4z", "1" * 64))

    def test_attestation_without_payload(self):
        self.gh.attestations["2" * 64] = {"attestations": [{"bundle": {"dsseEnvelope": {}}}]}
        with self.assertRaises(deploy.DeployError):
            deploy.attestation_check(REPO, "x.c4z", "2" * 64)

    def test_gh_version(self):
        self.assertEqual(deploy.gh_version(), (2, 103, 2))
        self.gh.version = "2.46.0"
        self.assertEqual(deploy.gh_version(), (2, 46, 0))
        deploy.run_gh = lambda args, input=None: "gh version DEV\n"
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.gh_version()
        self.assertIn("cannot read gh's version", str(ctx.exception))

    def test_tag_commit_annotated_and_lightweight(self):
        self.assertEqual(deploy.tag_commit(REPO, "v1.0"), COMMIT)
        self.assertTrue(self.gh.api_calls("GET", "git/tags/" + tag_object("v1.0")))
        self.gh.annotated = False
        self.assertEqual(deploy.tag_commit(REPO, "v1.0"), COMMIT)
        with self.assertRaises(deploy.DeployError):
            deploy.tag_commit(REPO, "v9.9")

    def test_check_commit(self):
        deploy.check_commit(REPO, OTHER_COMMIT)
        with self.assertRaises(deploy.DeployError) as ctx:
            deploy.check_commit(REPO, "d" * 40)
        self.assertIn("no commit %s in octo/aqara" % ("d" * 40), str(ctx.exception))

    def test_fetch_manifest(self):
        self.assertEqual(deploy.fetch_manifest(REPO, "v1.0")["build"], BUILD)
        self.gh.assets["v1.0"] = release_assets(with_manifest=False)
        self.assertIsNone(deploy.fetch_manifest(REPO, "v1.0"))
        with self.assertRaises(deploy.GhError):
            deploy.fetch_manifest(REPO, "v9.9")

    def test_clip(self):
        self.assertEqual(deploy.clip("a  b\nc"), "a b c")
        self.assertEqual(len(deploy.clip("x" * 500)), 140)
        self.assertTrue(deploy.clip("x" * 500).endswith("…"))

    def test_ref_name(self):
        self.assertEqual(deploy.ref_name("v1.0"), "v1.0")
        self.assertEqual(deploy.ref_name(OTHER_COMMIT), "commit ccccccc")


class PrivateDataTest(unittest.TestCase):
    """The rules tools/gh-discussion.py applies (docs/scaffold-design.md, section 2), on notes and briefs."""

    IPV4 = "an IPv4 address that is neither a documented placeholder nor a textbook example"
    MAC = "a MAC address outside the documentation range 00:00:5e:00:53:xx"
    EMAIL = "an e-mail address outside the documentation domains"
    SECRET = "a password or Thread key after the word that names it (the placeholder is TEST-KEY-NOT-REAL)"
    SETUP_CODE = "a Matter pairing code that is not the SDK's published example"
    DATASET = "a Thread operational dataset, which holds the network key"
    IDENTITY = (
        "a Matter or Thread identity (fabric id, unique id, extended PAN id or address) that is not a placeholder"
    )
    IPV6 = "an IPv6 address outside the documentation prefixes 2001:db8:: and fd00:db8::"
    # The manuals' examples, which .gitleaks.toml may let through: assembled, as above.
    MANUAL_ADDRESS = "192.168" + ".1.20"
    TEXTBOOK_LAN = "10.10" + ".10.10"

    def test_placeholders_and_what_names_no_device_or_person_pass(self):
        self.assertEqual(deploy.private_findings(ALLOWED), [])

    def test_each_rule_refuses_its_kind(self):
        for text, meaning in (
            ("the Matter server at " + HOUSE_ADDRESS, "an address in the house subnet 10.0.1.x"),
            ("the house subnet 10.0." + "1.x", "an address in the house subnet 10.0.1.x"),
            ("padded 010.000." + "001.020", "an address in the house subnet 10.0.1.x"),
            ("short form 10.0." + "276", "an address in the house subnet 10.0.1.x"),
            ("a Matter server at " + LAN_ADDRESS, self.IPV4),
            ("a Matter server at " + NEAR_PLACEHOLDER + ".", self.IPV4),
            # .gitleaks.toml lets the manual's examples through; a note or a brief never needs them.
            ("a Matter server at " + self.MANUAL_ADDRESS, self.IPV4),
            ("a Matter server at " + self.TEXTBOOK_LAN, self.IPV4),
            ("MAC " + REAL_MAC, self.MAC),
            ("MAC " + REAL_MAC_DASHES, self.MAC),
            ("Ethernet " + REAL_MAC.upper(), self.MAC),
            ("account " + REAL_EMAIL, self.EMAIL),
            ("the %s: %s" % (PASSWORD_WORD, REAL_PASSWORD), self.SECRET),
            ("%s=%s" % (PASSWORD_WORD.upper(), REAL_PASSWORD), self.SECRET),
            ('pass%s = "%s"' % ("wd", REAL_PASSWORD), self.SECRET),
            ("network key: " + REAL_KEY, self.SECRET),
            ('"networkKey": "' + REAL_KEY.upper() + '"', self.SECRET),
            ("PSKc=" + REAL_KEY, self.SECRET),
            ("network key: TEST-KEY-NOT-REAL" + "X", self.SECRET),
            ("the code " + REAL_SETUP_CODE, self.SETUP_CODE),
            ("pairing code " + REAL_SETUP_DIGITS, self.SETUP_CODE),
            ("setup_code: " + REAL_SETUP_DIGITS, self.SETUP_CODE),
            ("QR " + REAL_QR, self.SETUP_CODE),
            ("dataset " + REAL_DATASET, self.DATASET),
            ("exported as " + REAL_DATASET.upper(), self.DATASET),
            ("fabric_id: " + REAL_FABRIC, self.IDENTITY),
            ('{"compressed_fabric_id": "0x%s"}' % REAL_FABRIC.lower(), self.IDENTITY),
            ("xpanid=" + REAL_FABRIC, self.IDENTITY),
            ("the unique id: " + REAL_FABRIC * 2, self.IDENTITY),
            ("route " + REAL_IPV6 + "/64", self.IPV6),
            ("address [" + REAL_PUBLIC_IPV6 + "]:5540", self.IPV6),
            ("link-local fe80::" + "a6cf:12ff:fe34:5678", self.IPV6),
        ):
            with self.subTest(text=text):
                self.assertEqual(deploy.private_findings("a first line\n" + text), [meaning + " (line 2)"])
                with self.assertRaises(deploy.DeployError) as ctx:
                    deploy.refuse_private(ALLOWED + text, "--note")
                self.assertIn("--note holds private data: " + meaning, str(ctx.exception))

    def test_one_reason_per_rule_and_never_the_data(self):
        text = "\n".join(
            (
                "Matter servers at " + LAN_ADDRESS + " and " + NEAR_PLACEHOLDER,
                "MAC " + REAL_MAC,
                "%s: %s" % (PASSWORD_WORD, REAL_PASSWORD),
                "code " + REAL_SETUP_CODE,
                "dataset " + REAL_DATASET,
                "fabric id: " + REAL_FABRIC,
                "route " + REAL_IPV6,
            )
        )
        found = deploy.private_findings(text)
        self.assertEqual(
            found,
            [
                self.IPV4 + " (line 1)",
                self.MAC + " (line 2)",
                self.SECRET + " (line 3)",
                self.SETUP_CODE + " (line 4)",
                self.DATASET + " (line 5)",
                self.IDENTITY + " (line 6)",
                self.IPV6 + " (line 7)",
            ],
        )
        for secret in (LAN_ADDRESS, NEAR_PLACEHOLDER, REAL_MAC, REAL_PASSWORD, REAL_DATASET, REAL_IPV6):
            self.assertNotIn(secret, " ".join(found))
        # An address in the house subnet is named once, by its own rule.
        self.assertEqual(deploy.private_findings(HOUSE_ADDRESS), ["an address in the house subnet 10.0.1.x (line 1)"])

    def test_no_rule_of_the_other_projects(self):
        """The Modern Forms client id and cloud identity, the Hue bridge id and the Apple TV's pairing keys and
        identity name nothing here."""
        self.assertEqual(
            [meaning for _, meaning, _ in deploy.PRIVATE_PATTERNS],
            [
                "an address in the house subnet 10.0.1.x",
                self.IPV4,
                self.MAC,
                self.EMAIL,
                self.SECRET,
                self.SETUP_CODE,
                self.DATASET,
                self.IDENTITY,
                self.IPV6,
            ],
        )

    def test_the_same_rules_as_gh_discussion(self):
        """tools/gh-discussion.py and deploy.py refuse the same text (docs/scaffold-design.md,
        section 2): the same patterns, and the same verdict on every match of the samples."""
        path = os.path.join(TOOLS, "gh-discussion.py")
        if not os.path.isfile(path):
            self.skipTest("tools/gh-discussion.py is not in this checkout")
        spec = importlib.util.spec_from_file_location("gh_discussion", path)
        gh_discussion = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(gh_discussion)
        self.assertEqual(
            [(pattern.pattern, pattern.flags, meaning) for pattern, meaning, _ in deploy.PRIVATE_PATTERNS],
            [(pattern.pattern, pattern.flags, meaning) for pattern, meaning, _ in gh_discussion.PRIVATE_PATTERNS],
        )
        samples = ALLOWED.splitlines()
        samples += [HOUSE_ADDRESS, LAN_ADDRESS, NEAR_PLACEHOLDER, self.MANUAL_ADDRESS, self.TEXTBOOK_LAN, REAL_MAC]
        samples += [REAL_MAC_DASHES, REAL_EMAIL, "%s: %s" % (PASSWORD_WORD, REAL_PASSWORD), "PSKc: " + REAL_KEY]
        samples += [REAL_SETUP_CODE, "pairing code " + REAL_SETUP_DIGITS, REAL_QR, REAL_DATASET]
        samples += ["fabric_id=" + REAL_FABRIC, REAL_IPV6, REAL_PUBLIC_IPV6]
        rules = zip(deploy.PRIVATE_PATTERNS, gh_discussion.PRIVATE_PATTERNS, strict=True)
        for (pattern, meaning, ours), (_pattern, _meaning, theirs) in rules:
            for sample in samples:
                for match in pattern.finditer(sample):
                    with self.subTest(rule=meaning, found=match.group(0)):
                        self.assertEqual(ours(match), theirs(match))
        for sample in samples:
            with self.subTest(sample=sample):
                self.assertEqual(
                    bool(deploy.private_findings(sample)), bool(gh_discussion.check_text(sample, None)), sample
                )


# ---------------------------------------------------------------------------
# start
# ---------------------------------------------------------------------------


class StartTest(DeployCase):
    def test_start_creates_deployment_brief_and_record(self):
        code, out, err = self.run_main("start", "--note", "changes <capabilities>: reboot the controller afterwards")
        self.assertEqual(code, 0, err)
        posts = self.gh.api_calls("POST", "deployments")
        self.assertEqual(len(posts), 2, posts)  # the deployment, then its in_progress status
        path, body = posts[0]
        self.assertEqual(path, "repos/octo/aqara/deployments")
        self.assertEqual(body["ref"], "v1.0")
        self.assertEqual(body["environment"], "house")
        self.assertIs(body["auto_merge"], False)
        self.assertEqual(body["required_contexts"], [])
        self.assertIs(body["production_environment"], True)
        self.assertEqual(body["description"], "Build 42 (v1.0) to the house")
        self.assertEqual(body["payload"]["tag"], "v1.0")
        self.assertEqual(body["payload"]["build"], BUILD)
        self.assertEqual(body["payload"]["commit"], COMMIT)
        self.assertEqual(body["payload"]["packages"], {n: sha(d) for n, d in PACKAGE_BYTES.items()})
        self.assertIn("reboot", body["payload"]["note"])
        self.assertEqual(
            posts[1][1], {"state": "in_progress", "description": "Packages verified; install through Composer pending"}
        )

        with open(self.release_file("deployment.json")) as handle:
            record = json.load(handle)
        self.assertEqual((record["id"], record["tag"], record["build"], record["commit"]), (501, "v1.0", BUILD, COMMIT))
        self.assertTrue(record["url"].endswith("/deployments/501"))
        self.assertTrue(record["created"])
        for name in PACKAGES:
            self.assertTrue(os.path.isfile(self.release_file(name)))
        self.assertIn("downloaded 3 files", out)

        lines = out.strip().splitlines()
        self.assertEqual(lines[-2], self.release_file("BRIEF.md"))
        self.assertEqual(lines[-1], record["url"])

        brief = self.read_brief()
        self.assertTrue(brief.startswith("# Install build 42 (v1.0) on the house\n"), brief[:80])
        self.assertIn("https://github.com/octo/aqara/releases/download/v1.0/%s" % PACKAGE, brief)
        self.assertIn(sha(PACKAGE_BYTES[PACKAGE]), brief)
        self.assertEqual(brief.count("Invoke-WebRequest"), 1)
        self.assertIn("Get-FileHash", brief)
        self.assertIn(
            "Fetch the release's package (aqara_matter.c4z) into `C:\\c4-aqara\\drivers\\v1.0\\` and check its sha256:",
            brief,
        )
        self.assertIn(
            '1. Driver ▸ "Add or Update Driver or Agent…"; pick `aqara_matter.c4z` in '
            "`C:\\c4-aqara\\drivers\\v1.0\\`. Composer updates every existing device of this driver in place.",
            brief,
        )
        self.assertIn("no LAN address, no MAC address, no Matter identity and no pairing code.", brief)
        self.assertIn(
            "- Every device's `Driver Version` = 42 (every device of the driver aqara_matter); name any device "
            "that shows another value. A value that ends in `-dev` (42-dev) is a development build, not this "
            "release: report it.",
            brief,
        )
        self.assertIn("- Every device's `Debug Mode` = Off (deploy/house.yaml); report a device that differs", brief)
        self.assertIn("- No device has a `Dev Server` row (only a development build has one)", brief)
        self.assertIn("the driver's status texts", brief)
        self.assertIn(APPROVAL, brief)
        self.assertIn('If Composer asks "Restart Director?"', brief)
        self.assertIn(REBOOT, brief)
        self.assertIn("Never delete and re-add a device", brief)
        self.assertIn('"Overwrite Driver or Agent?" with the reason "Current version is newer"', brief)
        self.assertIn("(one tools/serve_install.py served)", brief)
        self.assertIn('Note from the coordinator: "changes <capabilities>: reboot the controller afterwards"', brief)
        self.assertIn("--signer-workflow octo/aqara/.github/workflows/release.yml", brief)
        self.assertIn("- Build 42, commit %s, on main;" % COMMIT, brief)
        self.assertIn("no LAN address, no MAC address, no Matter identity and no pairing code", brief)
        self.assertIn("screenshots under C:\\c4-aqara\\shots\\", brief)
        for leftover in (
            "c4-hue",
            "c4-mf",
            "c4-awol",
            "bridge",
            "Bridge",
            "Stream",
            "hue_",
            "fan",
            "Modern Forms",
            "awol",
            "AWOL",
            "projector",
            "PJLink",
        ):
            self.assertNotIn(leftover, brief)
        self.assertEqual(deploy.private_findings(brief), [])

    def test_start_takes_the_newest_release_and_never_a_prerelease_or_a_draft(self):
        self.gh.assets["v1.1-beta.1"] = {}
        self.gh.assets["v1.1"] = {}
        self.gh.drafts.add("v1.1")
        code, out, err = self.run_main("start")
        self.assertEqual(code, 0, err)
        self.assertEqual(self.gh.deployments[max(self.gh.deployments)]["ref"], "v1.0")

    def test_start_without_a_release(self):
        self.unpublish()
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("octo/aqara has no published release (a prerelease needs --tag)", err)
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])

    def test_start_refuses_while_in_progress(self):
        self.gh.add_deployment("v1.0", 40, ["in_progress"])
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("still in_progress", err)
        self.assertIn("--supersede", err)
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])
        self.assertEqual(self.gh.calls_matching("release"), [])

    def test_start_refuses_while_a_deployment_has_no_status(self):
        self.gh.add_deployment("v1.0", 40, [])
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("pending", err)

    def test_start_supersedes(self):
        old = self.gh.add_deployment("v1.0", 40, ["in_progress"])
        code, out, err = self.run_main("start", "--supersede")
        self.assertEqual(code, 0, err)
        latest = self.gh.statuses[old["id"]][-1]
        self.assertEqual(latest["state"], "inactive")
        self.assertIn("Superseded", latest["description"])
        self.assertIn("superseded deployment %d" % old["id"], out)
        new_id = max(self.gh.deployments)
        self.assertNotEqual(new_id, old["id"])
        self.assertEqual(self.gh.statuses[new_id][-1]["state"], "in_progress")

    def test_start_refuses_a_package_without_attestation(self):
        """There is no --no-attestation: a package without provenance is not the release's (the Hue
        project's I-9), and nothing is verified or created before the refusal."""
        self.use_two_packages()
        del self.gh.attestations[sha(TWO_PACKAGE_BYTES[SECOND])]
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("no provenance attestation for %s" % SECOND, err)
        self.assertIn("did not come from it", err)
        self.assertNotIn("--no-attestation", err)
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])
        self.assertEqual(self.gh.calls_matching("attestation"), [], "nothing is verified before the refusal")
        with contextlib.redirect_stderr(io.StringIO()) as usage, self.assertRaises(SystemExit) as caught:
            deploy.main(["start", "--no-attestation", "--file", self.house])
        self.assertEqual(2, caught.exception.code)
        self.assertIn("unrecognized arguments: --no-attestation", usage.getvalue())

    def test_start_without_any_attestation_is_refused(self):
        self.use_two_packages()
        self.gh.attestations.clear()
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("no provenance attestation for %s, %s" % (PACKAGE, SECOND), err)
        self.assertEqual(self.gh.calls_matching("attestation"), [])
        self.assertFalse(os.path.isfile(self.release_file("BRIEF.md")))

    def test_start_verifies_each_package_against_the_release_workflow(self):
        self.use_two_packages()
        code, out, err = self.run_main("start")
        self.assertEqual(code, 0, err)
        names = sorted(TWO_PACKAGE_BYTES)
        calls = self.gh.calls_matching("attestation", "verify")
        self.assertEqual([args[2] for args, _ in calls], [self.release_file(name) for name in names])
        policy = [
            "--repo",
            "octo/aqara",
            "--signer-workflow",
            "octo/aqara/.github/workflows/release.yml",
            "--source-digest",
            COMMIT,
            "--signer-digest",
            COMMIT,
            "--deny-self-hosted-runners",
        ]
        for args, _ in calls:
            self.assertEqual(args[3:], policy + ["--format", "json"])
        self.assertIn("commit %s is on main" % COMMIT, out)
        self.assertEqual(
            [("repos/octo/aqara/compare/%s...main?per_page=1" % COMMIT, None)], self.gh.api_calls("GET", "compare")
        )
        signer = "https://github.com/octo/aqara/.github/workflows/release.yml@refs/heads/main"
        self.assertIn("attestation %s: verified (gh 2.103.2), signed by %s" % (SECOND, signer), out)
        brief = self.read_brief()
        for name in names:
            self.assertIn("- %s: provenance verified, signed by %s" % (name, signer), brief)
        self.assertIn(
            "Verified on the VM with gh 2.103.2: `gh attestation verify <file> %s` for each package, the "
            "certificate's ref then checked to be refs/heads/main or refs/tags/v1.0 and its runner github-hosted"
            % " ".join(policy),
            brief,
        )
        # Two packages: both named, both fetched, both picked at once.
        self.assertIn(
            "Fetch the 2 packages of the release (aqara_matter.c4z and aqara_second.c4z) into "
            "`C:\\c4-aqara\\drivers\\v1.0\\` and check every sha256:",
            brief,
        )
        self.assertIn("pick both files from `C:\\c4-aqara\\drivers\\v1.0\\` at once", brief)
        self.assertIn("(every device of the drivers aqara_matter and aqara_second)", brief)
        self.assertEqual(brief.count("Invoke-WebRequest"), 2)

    def test_start_refuses_a_tag_whose_commit_is_off_main(self):
        """A tag pushed on a commit off main runs that commit's own release.yml (the Hue project's
        I-2, path a): refused before any attestation is looked at."""
        self.gh.on_main = set()
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("the tag's commit %s is not on main" % COMMIT, err)
        self.assertIn("'diverged'", err)
        self.assertEqual(self.gh.calls_matching("attestation"), [])
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])

    def test_start_refuses_packages_attested_from_another_commit(self):
        """An older release's genuine packages swapped in under this tag's manifest (the Hue
        project's I-2, path b)."""
        self.gh.signed_commit[sha(PACKAGE_BYTES[PACKAGE])] = OTHER_COMMIT
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("%s: gh attestation verify refused it" % PACKAGE, err)
        self.assertIn("expected SourceRepositoryDigest to be %s, got %s" % (COMMIT, OTHER_COMMIT), err)
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])

    def test_start_accepts_a_release_cut_from_its_pushed_tag(self):
        self.gh.signed_ref[sha(PACKAGE_BYTES[PACKAGE])] = "refs/tags/v1.0"
        code, out, err = self.run_main("start")
        self.assertEqual(code, 0, err)
        self.assertEqual(1, len(self.gh.calls_matching("attestation", "verify")), "one verification per package")
        self.assertIn(
            "%s: provenance verified, signed by "
            "https://github.com/octo/aqara/.github/workflows/release.yml@refs/tags/v1.0" % PACKAGE,
            self.read_brief(),
        )

    def test_start_refuses_an_attestation_another_workflow_signed(self):
        digest = sha(PACKAGE_BYTES[PACKAGE])
        self.gh.verify_failures[digest] = (
            "Loaded digest sha256:%s for file://aqara_matter.c4z\n✗ Verification failed\n"
            'Error: verifying with issuer "sigstore.dev": certificate SAN '
            "https://github.com/octo/aqara/.github/workflows/scorecard.yml@refs/heads/main does not match" % digest
        )
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("%s: gh attestation verify refused it" % PACKAGE, err)
        self.assertIn("the signer must be octo/aqara/.github/workflows/release.yml", err)
        self.assertIn("scorecard.yml", err)
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])
        self.assertFalse(os.path.isfile(self.release_file("BRIEF.md")))

    def test_start_refuses_a_gh_that_cannot_pin_the_signer(self):
        for version in ("2.46.0", "2.101.0"):
            with self.subTest(version=version):
                self.gh.version = version
                code, out, err = self.run_main("start")
                self.assertEqual(code, 1)
                self.assertIn("gh %s cannot check who signed the attestations" % version, err)
                self.assertIn("needs gh 2.102.0 or newer", err)
        self.assertEqual(self.gh.calls_matching("attestation"), [])
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])
        self.gh.version = "2.102.0"
        code, out, err = self.run_main("start")
        self.assertEqual(code, 0, err)

    def test_start_refuses_when_gh_verifies_nothing(self):
        digest = sha(PACKAGE_BYTES[PACKAGE])
        for printed, reason in (
            ("[]\n", "reported no verified attestation"),
            ('{"verified": true}', "reported no verified attestation"),
            ("✓ Verification succeeded!", "not JSON"),
        ):
            with self.subTest(printed=printed):
                self.gh.verify_output[digest] = printed
                code, out, err = self.run_main("start")
                self.assertEqual(code, 1)
                self.assertIn("%s: gh attestation verify" % PACKAGE, err)
                self.assertIn(reason, err)
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])

    def test_start_checks_the_signer_gh_reports(self):
        """A gh that matched loosely (as 2.51 to 2.101 did) still cannot pass a lookalike signer, nor
        a run from another ref than main and this tag."""
        digest = sha(PACKAGE_BYTES[PACKAGE])
        for result in (
            verified_result(workflow=".github/workflows/release.yml.bak.yml"),
            verified_result(workflow=".github/workflows/Release.yml"),
            verified_result(workflow=".github/workflows/scorecard.yml"),
            verified_result(repo="octo/aqara-fork"),
            verified_result(ref="refs/heads/feature"),
            verified_result(ref="refs/tags/v0.9"),
            verified_result(ref="refs/tags/v1.0-beta.1"),
            verified_result(ref="refs/heads/main/x"),
            {"verificationResult": {"signature": {}}},
            "not an object",
        ):
            with self.subTest(result=result):
                self.gh.verify_output[digest] = json.dumps([verified_result(), result])
                code, out, err = self.run_main("start")
                self.assertEqual(code, 1)
                self.assertIn("%s: a verified attestation names the signer" % PACKAGE, err)
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])
        # A release cut from its pushed tag, and the owner's name in another case, are the same signer.
        self.gh.verify_output[digest] = json.dumps(
            [verified_result(ref="refs/tags/v1.0"), verified_result(repo="Octo/Aqara")]
        )
        code, out, err = self.run_main("start")
        self.assertEqual(code, 0, err)
        self.assertIn(
            "%s: provenance verified, signed by "
            "https://github.com/Octo/Aqara/.github/workflows/release.yml@refs/heads/main, "
            "https://github.com/octo/aqara/.github/workflows/release.yml@refs/tags/v1.0" % PACKAGE,
            self.read_brief(),
        )

    def test_start_checks_the_commit_ref_and_runner_gh_reports(self):
        """A gh that ignored --source-digest or --deny-self-hosted-runners still cannot pass another
        commit, a certificate whose source ref differs from main and this tag, or a self-hosted runner."""
        digest = sha(PACKAGE_BYTES[PACKAGE])
        mixed = verified_result()
        mixed["verificationResult"]["signature"]["certificate"]["sourceRepositoryRef"] = "refs/heads/feature"
        missing = verified_result()
        del missing["verificationResult"]["signature"]["certificate"]["sourceRepositoryDigest"]
        for result, shown in (
            (verified_result(commit=OTHER_COMMIT), OTHER_COMMIT),
            (mixed, "refs/heads/feature"),
            (missing, "None"),
        ):
            with self.subTest(shown=shown):
                self.gh.verify_output[digest] = json.dumps([result])
                code, out, err = self.run_main("start")
                self.assertEqual(code, 1)
                self.assertIn("%s: a verified attestation was made from" % PACKAGE, err)
                self.assertIn(shown, err)
        self.gh.verify_output[digest] = json.dumps([verified_result(), verified_result(runner="self-hosted")])
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("%s: a verified attestation's certificate has runnerEnvironment 'self-hosted'" % PACKAGE, err)
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])

    def test_start_fails_on_attestation_subject_mismatch(self):
        digest = sha(PACKAGE_BYTES[PACKAGE])
        self.gh.attestations[digest] = attestation_for("f" * 64, name=PACKAGE)
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("none names its digest", err)

    def test_start_needs_the_manifest(self):
        self.gh.assets["v1.0"] = release_assets(with_manifest=False)
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("lacks manifest.json", err)
        self.assertIn("the Release workflow attaches it", err)
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])

    def test_start_refuses_a_commit_that_is_not_the_tags(self):
        self.gh.tags["v1.0"] = OTHER_COMMIT
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("commit", err)

    def test_start_refuses_a_tampered_package(self):
        self.gh.assets["v1.0"][PACKAGE] = b"not the package"
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn(PACKAGE, err)
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])

    def test_start_refuses_a_private_note_before_doing_anything(self):
        for note in (
            "the Matter server at " + HOUSE_ADDRESS + " answered",
            "Composer shows MAC " + REAL_MAC,
            "the %s: %s was set" % (PASSWORD_WORD, REAL_PASSWORD),
            "its network key: " + REAL_KEY,
            "the code " + REAL_SETUP_CODE,
            "fabric id: " + REAL_FABRIC,
            "the account " + REAL_EMAIL,
        ):
            with self.subTest(note=note):
                code, out, err = self.run_main("start", "--note", note)
                self.assertEqual(code, 1)
                self.assertIn("--note holds private data", err)
        self.assertEqual(self.gh.calls, [])

    def test_start_refuses_a_brief_with_private_data(self):
        deploy.render_brief = lambda *args, **kwargs: "# A brief\n\nThe sensor's MAC is %s.\n" % REAL_MAC
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertIn("the brief holds private data: a MAC address outside the documentation range", err)
        self.assertFalse(os.path.isfile(self.release_file("BRIEF.md")))

    def test_start_writes_the_record_before_the_status_can_fail(self):
        self.gh.fail_once = ("POST", "statuses")
        code, out, err = self.run_main("start")
        self.assertEqual(code, 1)
        self.assertTrue(os.path.isfile(self.release_file("deployment.json")))
        self.assertFalse(os.path.isfile(self.release_file("BRIEF.md")))
        self.assertEqual(len(self.gh.deployments), 1)

    def test_start_with_bad_tag(self):
        code, out, err = self.run_main("start", "--tag", "1.0")
        self.assertEqual(code, 1)
        self.assertIn("--tag", err)


# ---------------------------------------------------------------------------
# done, failed
# ---------------------------------------------------------------------------


class DoneTest(DeployCase):
    def start(self):
        code, out, err = self.run_main("start")
        self.assertEqual(code, 0, err)
        return max(self.gh.deployments)

    def test_done_records_success(self):
        dep_id = self.start()
        code, out, err = self.run_main("done", "--devices", "1", "--note", "no Restart Director prompt")
        self.assertEqual(code, 0, err)
        latest = self.gh.statuses[dep_id][-1]
        self.assertEqual(latest["state"], "success")
        self.assertEqual(
            latest["description"],
            "Driver Version 42 on 1 devices, settings as deploy/house.yaml; no Restart Director prompt",
        )
        self.assertIn("current: v1.0 build 42", out)
        with open(self.release_file("deployment.json")) as handle:
            self.assertEqual(json.load(handle)["result"], "success")

    def test_done_without_devices(self):
        dep_id = self.start()
        code, out, err = self.run_main("done")
        self.assertEqual(code, 0, err)
        self.assertEqual(
            self.gh.statuses[dep_id][-1]["description"],
            "Driver Version 42 on every device, settings as deploy/house.yaml",
        )

    def test_done_refuses_when_the_assets_changed(self):
        dep_id = self.start()
        self.gh.assets["v1.0"]["manifest.json"] = json.dumps(manifest_for(build=43)).encode()
        code, out, err = self.run_main("done", "--devices", "1")
        self.assertEqual(code, 1)
        self.assertIn("now carries build 43", err)
        self.assertEqual(self.gh.statuses[dep_id][-1]["state"], "in_progress")
        other = {n: b"replaced " + d for n, d in PACKAGE_BYTES.items()}
        self.gh.assets["v1.0"]["manifest.json"] = json.dumps(manifest_for(packages=other)).encode()
        code, out, err = self.run_main("done", "--devices", "1")
        self.assertEqual(code, 1)
        self.assertIn("replaced", err)

    def test_done_refuses_when_the_manifest_stopped_being_the_releases(self):
        dep_id = self.start()
        for manifest in (manifest_for(tag=None), manifest_for(dev=True)):
            with self.subTest(manifest=manifest):
                self.gh.assets["v1.0"]["manifest.json"] = json.dumps(manifest).encode()
                code, out, err = self.run_main("done", "--devices", "1")
                self.assertEqual(code, 1)
                self.assertIn("the release v1.0 changed after start", err)
        self.assertEqual(self.gh.statuses[dep_id][-1]["state"], "in_progress")

    def test_done_by_deployment_id(self):
        dep = self.gh.add_deployment("v1.0", BUILD, ["in_progress"])
        code, out, err = self.run_main("done", "--deployment", str(dep["id"]), "--devices", "1")
        self.assertEqual(code, 0, err)
        self.assertEqual(self.gh.statuses[dep["id"]][-1]["state"], "success")

    def test_done_without_a_record(self):
        code, out, err = self.run_main("done")
        self.assertEqual(code, 1)
        self.assertIn("deployment.json", err)
        self.assertIn("--deployment", err)

    def test_done_and_failed_refuse_a_bad_tag(self):
        for argv in (("done", "--tag", "../v1.0"), ("failed", "--tag", "1.0", "--note", "x")):
            with self.subTest(argv=argv):
                code, out, err = self.run_main(*argv)
                self.assertEqual(code, 1)
                self.assertIn("--tag must look like", err)
        self.assertEqual(self.gh.calls, [])

    def test_done_of_an_older_release_succeeds_and_says_so(self):
        dep_id = self.start()
        self.gh.assets["v1.1"] = release_assets(manifest_for(build=50, tag="v1.1"))
        code, out, err = self.run_main("done", "--tag", "v1.0", "--devices", "1")
        self.assertEqual(code, 0, err)
        self.assertEqual(self.gh.statuses[dep_id][-1]["state"], "success")
        self.assertIn("not current: newest release v1.1 build 50, observed build 42 (v1.0)", out)

    def test_done_and_failed_without_a_release(self):
        self.unpublish()
        for argv in (("done",), ("failed", "--note", "Composer refused the file")):
            with self.subTest(argv=argv):
                code, out, err = self.run_main(*argv)
                self.assertEqual(code, 1)
                self.assertIn("octo/aqara has no published release", err)

    def test_failed_records_failure(self):
        dep_id = self.start()
        code, out, err = self.run_main("failed", "--note", "Composer refused the file; the house still runs build 40")
        self.assertEqual(code, 0, err)
        latest = self.gh.statuses[dep_id][-1]
        self.assertEqual(latest["state"], "failure")
        self.assertIn("still runs build 40", latest["description"])
        code, out, err = self.run_main("status")
        self.assertEqual(code, 3)

    def test_failed_and_done_refuse_a_private_note(self):
        dep_id = self.start()
        before = len(self.gh.calls)
        for argv in (
            ("failed", "--note", "the Matter server at " + HOUSE_ADDRESS + " did not answer"),
            ("done", "--note", "the %s: %s" % (PASSWORD_WORD, REAL_PASSWORD)),
            ("done", "--note", "paired with " + REAL_SETUP_CODE),
        ):
            with self.subTest(argv=argv):
                code, out, err = self.run_main(*argv)
                self.assertEqual(code, 1)
                self.assertIn("--note holds private data", err)
        self.assertEqual(len(self.gh.calls), before)
        self.assertEqual(self.gh.statuses[dep_id][-1]["state"], "in_progress")


# ---------------------------------------------------------------------------
# record
# ---------------------------------------------------------------------------


class RecordTest(DeployCase):
    def test_record_with_matching_manifest(self):
        code, out, err = self.run_main(
            "record", "--tag", "v1.0", "--build", "42", "--at", AT, "--note", "installed by hand"
        )
        self.assertEqual(code, 0, err)
        dep = self.gh.deployments[max(self.gh.deployments)]
        self.assertEqual(dep["ref"], "v1.0")
        self.assertIs(dep["payload"]["recorded"], True)
        self.assertIs(dep["payload"]["dev"], False)
        self.assertEqual(dep["payload"]["installed_at"], AT)
        self.assertEqual(dep["payload"]["build"], BUILD)
        self.assertEqual(dep["payload"]["commit"], COMMIT)
        self.assertEqual(dep["payload"]["packages"], {n: sha(d) for n, d in PACKAGE_BYTES.items()})
        status = self.gh.statuses[dep["id"]][-1]
        self.assertEqual(status["state"], "success")
        self.assertIn("Driver Version 42 installed " + AT, status["description"])

    def test_record_refuses_another_build_than_the_manifest(self):
        code, out, err = self.run_main(
            "record", "--tag", "v1.0", "--build", "40", "--at", AT, "--note", "built on the VM"
        )
        self.assertEqual(code, 1)
        self.assertIn("--no-manifest", err)
        self.assertEqual(self.gh.deployments, {})

    def test_record_refuses_a_manifest_that_is_not_a_releases(self):
        self.gh.assets["v1.0"]["manifest.json"] = json.dumps(manifest_for(tag=None)).encode()
        code, out, err = self.run_main("record", "--tag", "v1.0", "--build", "42", "--at", AT, "--note", "x")
        self.assertEqual(code, 1)
        self.assertIn("is not a release build: manifest.json names the tag null", err)
        self.assertEqual(self.gh.deployments, {})

    def test_record_with_no_manifest_flag(self):
        """An out-of-band build is a development build, off the release even at its number."""
        code, out, err = self.run_main(
            "record",
            *("--tag", "v1.0", "--build", "40", "--at", AT, "--note", "built on the VM"),
            *("--no-manifest", "--commit", OTHER_COMMIT),
        )
        self.assertEqual(code, 3, err)
        dep = self.gh.deployments[max(self.gh.deployments)]
        self.assertEqual(dep["payload"]["build"], 40)
        self.assertEqual(dep["payload"]["packages"], {})
        self.assertEqual(dep["payload"]["commit"], OTHER_COMMIT)
        self.assertIs(dep["payload"]["recorded"], True)
        self.assertIs(dep["payload"]["dev"], True)
        self.assertIn("recording build 40 as a development build", err)
        self.assertIn("observed  v1.0 development build 40", out)
        self.assertIn("not current: newest release v1.0 build 42, observed development build 40 (v1.0)", out)
        self.assertIn("development build 40-dev installed", self.gh.statuses[dep["id"]][-1]["description"])

    def test_a_dev_build_with_the_releases_number_never_copies_its_hashes(self):
        """A dev build of the release's commit has the release's build number; recorded as the
        release's it would take its hashes and status would call it current."""
        for argv in (("--build", "42", "--no-manifest"), ("--build", "42-dev")):
            with self.subTest(argv=argv):
                code, out, err = self.run_main("record", "--tag", "v1.0", "--at", AT, "--note", "dev loop", *argv)
                self.assertEqual(code, 3, err)
                dep = self.gh.deployments[max(self.gh.deployments)]
                self.assertEqual(dep["payload"]["build"], BUILD)
                self.assertEqual(dep["payload"]["packages"], {})
                self.assertIsNone(dep["payload"]["commit"])
                self.assertIs(dep["payload"]["dev"], True)
                self.assertIn("not current: newest release v1.0 build 42, observed development build 42 (v1.0)", out)
                self.assertEqual(3, self.run_main("status")[0])
        # A release install ends it: the observed state is the release again.
        code, out, err = self.run_main("record", "--tag", "v1.0", "--build", "42", "--at", AT, "--note", "release")
        self.assertEqual(code, 0, err)
        self.assertIs(self.gh.deployments[max(self.gh.deployments)]["payload"]["dev"], False)

    def test_record_build_forms(self):
        for build in ("0", "-3", "42-DEV", "42dev", "42-dev-dev", "x", "42.0", "\u0664\u0662", ""):
            with self.subTest(build=build):
                code, out, err = self.run_main("record", "--tag", "v1.0", "--build", build, "--at", AT, "--note", "x")
                self.assertEqual(code, 1)
                self.assertIn("--build must be a positive integer, or N-dev", err)
        self.assertEqual(self.gh.calls, [])

    def test_record_without_a_manifest_in_the_release(self):
        self.gh.assets["v1.0"] = release_assets(with_manifest=False)
        code, out, err = self.run_main("record", "--tag", "v1.0", "--build", "40", "--at", AT, "--note", "x")
        self.assertEqual(code, 1)
        self.assertIn("--no-manifest", err)
        code, out, err = self.run_main(
            "record", "--tag", "v1.0", "--build", "40", "--at", AT, "--note", "x", "--no-manifest"
        )
        self.assertEqual(code, 3)  # recorded as a development build: off the release
        self.assertIsNone(self.gh.deployments[max(self.gh.deployments)]["payload"]["commit"])

    def test_record_a_build_that_no_release_carries(self):
        """Before the first release there is no tag: the deployment names the commit, and the build
        is a development build whichever way it is said."""
        for argv in (("--build", "17", "--no-manifest"), ("--build", "17-dev")):
            with self.subTest(argv=argv):
                code, out, err = self.run_main(
                    "record", *argv, "--at", AT, "--note", "a --dev build for the dev loop", "--commit", OTHER_COMMIT
                )
                self.assertEqual(code, 3, err)  # the newest release is v1.0, build 42
                dep = self.gh.deployments[max(self.gh.deployments)]
                self.assertEqual(dep["ref"], OTHER_COMMIT)
                self.assertEqual(dep["description"], "Build 17 (commit ccccccc) to the house")
                self.assertIsNone(dep["payload"]["tag"])
                self.assertEqual((dep["payload"]["build"], dep["payload"]["commit"]), (17, OTHER_COMMIT))
                self.assertEqual(dep["payload"]["packages"], {})
                self.assertIs(dep["payload"]["recorded"], True)
                self.assertIs(dep["payload"]["dev"], True)
                self.assertEqual(self.gh.statuses[dep["id"]][-1]["state"], "success")
                self.assertIn("development build 17-dev installed", self.gh.statuses[dep["id"]][-1]["description"])
                self.assertIn("recording build 17 as a development build (not the packages of commit ccccccc)", err)
                self.assertIn("observed  commit ccccccc development build 17", out)
                self.assertIn(
                    "not current: newest release v1.0 build 42, observed development build 17 (commit ccccccc)", out
                )

    def test_record_without_a_tag_needs_a_development_build_and_a_commit(self):
        for extra in ((), ("--no-manifest",), ("--commit", OTHER_COMMIT)):
            with self.subTest(extra=extra):
                code, out, err = self.run_main("record", "--build", "17", "--at", AT, "--note", "x", *extra)
                self.assertEqual(code, 1)
                self.assertIn("record needs --tag", err)
                self.assertIn("takes --commit SHA instead, with --no-manifest or --build N-dev", err)
        code, out, err = self.run_main("record", "--build", "17-dev", "--at", AT, "--note", "x")
        self.assertEqual(code, 1)
        self.assertIn("record needs --tag", err)
        self.assertEqual(self.gh.calls, [])

    def test_record_a_commit_github_does_not_have(self):
        code, out, err = self.run_main(
            "record", "--build", "17", "--at", AT, "--note", "x", "--no-manifest", "--commit", "d" * 40
        )
        self.assertEqual(code, 1)
        self.assertIn("no commit %s in octo/aqara" % ("d" * 40), err)
        self.assertEqual(self.gh.deployments, {})

    def test_record_a_dev_build_before_the_first_release(self):
        """The first hardware test of the scaffold: a --dev build, no release yet, no tag."""
        self.unpublish()
        code, out, err = self.run_main(
            "record", "--build", "9-dev", "--at", AT, "--note", "first dev build", "--commit", OTHER_COMMIT
        )
        self.assertEqual(code, 3, err)
        self.assertIn("release   none: no release published yet", out)
        self.assertIn("not current: newest release none, observed development build 9 (commit ccccccc)", out)

    def test_record_rejects_bad_time_and_unknown_tag(self):
        code, out, err = self.run_main("record", "--tag", "v1.0", "--build", "42", "--at", "yesterday", "--note", "x")
        self.assertEqual(code, 1)
        self.assertIn("--at", err)
        code, out, err = self.run_main(
            "record", "--tag", "v1.0", "--build", "42", "--at", "2026-12-02T21:04:00", "--note", "x"
        )
        self.assertEqual(code, 1)
        self.assertIn("offset", err)
        code, out, err = self.run_main("record", "--tag", "v9.9", "--build", "42", "--at", AT, "--note", "x")
        self.assertEqual(code, 1)
        self.assertIn("no tag v9.9", err)
        self.assertEqual(self.gh.deployments, {})

    def test_record_refuses_a_private_note(self):
        code, out, err = self.run_main(
            "record", "--tag", "v1.0", "--build", "42", "--at", AT, "--note", "installed at " + LAN_ADDRESS
        )
        self.assertEqual(code, 1)
        self.assertIn("--note holds private data: an IPv4 address that is neither a documented placeholder", err)
        self.assertEqual(self.gh.calls, [])


# ---------------------------------------------------------------------------
# status and validate
# ---------------------------------------------------------------------------


class StatusTest(DeployCase):
    def test_no_deployment_is_not_current(self):
        code, out, err = self.run_main("status")
        self.assertEqual(code, 3)
        self.assertIn("observed  none: no release installed yet", out)
        self.assertIn("not current: newest release v1.0 build 42, observed none", out)

    def test_agreement(self):
        self.gh.add_deployment("v1.0", BUILD, ["in_progress", "success"])
        code, out, err = self.run_main("status")
        self.assertEqual(code, 0, err)
        self.assertIn("current: v1.0 build 42", out)

    def test_build_or_tag_differs(self):
        self.gh.add_deployment("v1.0", 40, ["success"])
        self.assertEqual(self.run_main("status")[0], 3)
        self.gh.add_deployment("v1.1", BUILD, ["success"])
        self.assertEqual(self.run_main("status")[0], 3)

    def test_latest_status_counts(self):
        self.gh.add_deployment("v1.0", BUILD, ["success"])
        self.gh.add_deployment("v1.0", 43, ["in_progress", "failure"])
        code, out, err = self.run_main("status")
        self.assertEqual(code, 0, err)
        self.assertIn("v1.0 build 42", out)
        self.gh.add_deployment("v1.0", 43, ["success", "inactive"])
        self.assertEqual(self.run_main("status")[0], 0)

    def test_a_development_build_is_off_the_release_whatever_its_number(self):
        dep = self.gh.add_deployment("v1.0", BUILD, ["success"])
        dep["payload"]["dev"] = True
        code, out, err = self.run_main("status")
        self.assertEqual(code, 3)
        self.assertIn("observed  v1.0 development build 42, deployment", out)
        for value in (False, None, "true", 1):
            with self.subTest(dev=value):
                dep["payload"]["dev"] = value
                self.assertEqual(0, self.run_main("status")[0], "only dev: true marks a development build")

    def test_payload_as_string(self):
        dep = self.gh.add_deployment("v1.0", BUILD, ["success"])
        dep["payload"] = json.dumps(dep["payload"])
        self.assertEqual(self.run_main("status")[0], 0)

    def test_no_release_and_nothing_recorded_is_current(self):
        self.unpublish()
        code, out, err = self.run_main("status")
        self.assertEqual(code, 0, err)
        self.assertEqual(
            out.splitlines(),
            [
                "release   none: no release published yet",
                "observed  none: no release installed yet (no deployment of environment house is recorded as success)",
                "current: no release published and none installed",
            ],
        )

    def test_a_prerelease_counts_as_the_newest_and_a_draft_does_not(self):
        self.gh.add_deployment("v1.0", BUILD, ["success"])
        self.gh.assets["v1.1"] = {}
        self.gh.drafts.add("v1.1")
        self.assertEqual(self.run_main("status")[0], 0)
        self.gh.assets["v1.1-beta.1"] = release_assets(manifest_for(build=57, tag="v1.1-beta.1"))
        code, out, err = self.run_main("status")
        self.assertEqual(code, 3)
        self.assertIn("release   v1.1-beta.1 build 57", out)

    def test_a_release_without_a_manifest_is_compared_by_tag(self):
        self.gh.assets["v1.0"] = release_assets(with_manifest=False)
        self.gh.add_deployment("v1.0", BUILD, ["success"])
        code, out, err = self.run_main("status")
        self.assertEqual(code, 0, err)
        self.assertIn("release   v1.0 (no manifest.json)", out)

    def test_validate_online(self):
        code, out, err = self.run_main("validate", "--online")
        self.assertEqual(code, 0, err)
        self.assertIn("valid (drivers aqara_matter, debug_mode Off)", out)
        self.assertIn("manifest.json build 42, and its packages are the drivers: aqara_matter.c4z", out)
        self.write_house(drivers="aqara_matter aqara_second")
        code, out, err = self.run_main("validate", "--online")
        self.assertEqual(code, 1)
        self.gh.assets["v1.0"] = release_assets(with_manifest=False)
        code, out, err = self.run_main("validate", "--online")
        self.assertEqual(code, 1)
        self.assertIn("no manifest.json", err)
        self.assertEqual(self.run_main("validate")[0], 0)

    def test_validate_before_the_first_release(self):
        self.unpublish()
        code, out, err = self.run_main("validate")
        self.assertEqual(code, 0, err)
        self.assertEqual(self.gh.calls, [])
        code, out, err = self.run_main("validate", "--online")
        self.assertEqual(code, 0, err)
        self.assertIn("no release published yet: nothing to check online", out)

    def test_validate_refuses_an_invalid_file(self):
        self.write_house(release="v1.0")
        code, out, err = self.run_main("validate")
        self.assertEqual(code, 1)
        self.assertIn("is not valid:", err)
        self.assertIn("unknown key release", err)


# ---------------------------------------------------------------------------
# Prereleases (docs/prerelease-design.md)
# ---------------------------------------------------------------------------


class TagPatternTest(DeployCase):
    """v1.0 and v1.1-beta.1, and nothing else, wherever a tag is taken."""

    def test_is_tag(self):
        for tag in GOOD_TAGS:
            self.assertTrue(deploy.is_tag(tag), tag)
        for tag in BAD_TAGS + ("", " v1.0", "v1.0 ", "v1.0\n", "v1.1-beta.1\n", None):
            self.assertFalse(deploy.is_tag(tag), repr(tag))

    def test_is_prerelease(self):
        self.assertEqual([tag for tag in GOOD_TAGS if deploy.is_prerelease(tag)], [t for t in GOOD_TAGS if "-" in t])

    def test_start_and_record_refuse_a_bad_tag_before_any_call(self):
        for tag in ("v1.1-beta.0", "v1.0-rc1", "1.1-beta.1", "v1.1-beta.1\n", "none"):
            for argv in (
                ("start", "--tag", tag),
                ("record", "--tag", tag, "--build", "42", "--at", AT, "--note", "x"),
            ):
                with self.subTest(argv=argv):
                    code, out, err = self.run_main(*argv)
                    self.assertEqual(code, 1)
                    self.assertIn("--tag must look like v1.0 (a release) or v1.1-beta.1 (a prerelease)", err)
        self.assertEqual(self.gh.calls, [])


class PrereleaseTest(DeployCase):
    """The prerelease v1.1-beta.1 (build 57) is the newest, and its manifest lists two packages."""

    def setUp(self):
        super().setUp()
        self.gh.tags[BETA_TAG] = BETA_COMMIT
        manifest = manifest_for(build=BETA_BUILD, tag=BETA_TAG, commit=BETA_COMMIT, packages=BETA_PACKAGE_BYTES)
        self.gh.assets[BETA_TAG] = release_assets(manifest, packages=BETA_PACKAGE_BYTES)
        for name, data in BETA_PACKAGE_BYTES.items():
            self.gh.attestations[sha(data)] = attestation_for(sha(data), name=name)
        self.write_house(drivers=BETA_DRIVERS)

    def beta_file(self, name):
        return os.path.join(deploy.RELEASE_DIR, BETA_TAG, name)

    def test_validate_offline_and_online(self):
        code, out, err = self.run_main("validate")
        self.assertEqual(code, 0, err)
        self.assertIn("valid (drivers aqara_matter aqara_second,", out)
        code, out, err = self.run_main("validate", "--online")
        self.assertEqual(code, 0, err)
        self.assertIn("release v1.1-beta.1: manifest.json build 57,", out)
        self.assertIn("aqara_matter.c4z, aqara_second.c4z", out)

    def test_start_install_and_done(self):
        code, out, err = self.run_main("start", "--tag", BETA_TAG)
        self.assertEqual(code, 0, err)
        names = sorted(BETA_PACKAGE_BYTES)
        self.assertIn("downloaded 4 files", out)
        # The manifest first, then exactly the packages it names.
        downloads = [args for args, _ in self.gh.calls_matching("release", "download")]
        patterns = [[args[i + 1] for i, arg in enumerate(args) if arg == "--pattern"] for args in downloads]
        self.assertEqual(patterns, [["manifest.json", "SHA256SUMS.txt"], names])
        body = self.gh.api_calls("POST", "deployments")[0][1]
        self.assertEqual((body["ref"], body["description"]), (BETA_TAG, "Build 57 (v1.1-beta.1) to the house"))
        self.assertEqual(body["payload"]["packages"], {name: sha(data) for name, data in BETA_PACKAGE_BYTES.items()})
        verified = [args[2] for args, _ in self.gh.calls_matching("attestation", "verify")]
        self.assertEqual(verified, [self.beta_file(name) for name in names])

        with open(self.beta_file("BRIEF.md"), encoding="utf-8") as handle:
            brief = handle.read()
        self.assertTrue(brief.startswith("# Install build 57 (v1.1-beta.1, a prerelease) on the house\n"), brief[:80])
        self.assertIn("v1.1-beta.1 is a prerelease: a build for testing, marked Pre-release on GitHub", brief)
        self.assertEqual(brief.count("Invoke-WebRequest"), 2)
        for name, data in BETA_PACKAGE_BYTES.items():
            self.assertIn("https://github.com/octo/aqara/releases/download/v1.1-beta.1/%s" % name, brief)
            self.assertIn("    '%s' = '%s'" % (name, sha(data)), brief)
            self.assertIn("- %s: provenance verified, signed by" % name, brief)
        self.assertIn(
            "Fetch the 2 packages of the release (aqara_matter.c4z and aqara_second.c4z)",
            brief,
        )
        self.assertIn("pick both files from `C:\\c4-aqara\\drivers\\v1.1-beta.1\\` at once", brief)
        self.assertIn(
            "`Driver Version` = 57 (every device of the drivers aqara_matter and aqara_second)",
            brief,
        )
        self.assertIn(APPROVAL, brief)
        self.assertEqual(deploy.private_findings(brief), [])

        code, out, err = self.run_main("done", "--devices", "2")
        self.assertEqual(code, 0, err)
        self.assertIn("current: v1.1-beta.1 build 57", out)
        self.assertEqual(self.run_main("status")[0], 0)

    def test_three_packages_are_all_picked(self):
        more = dict(BETA_PACKAGE_BYTES, **{"aqara_extra.c4z": b"extra package bytes"})
        manifest = manifest_for(build=BETA_BUILD, tag=BETA_TAG, commit=BETA_COMMIT, packages=more)
        self.gh.assets[BETA_TAG] = release_assets(manifest, packages=more)
        for name, data in more.items():
            self.gh.attestations[sha(data)] = attestation_for(sha(data), name=name)
        self.write_house(drivers=BETA_DRIVERS + " aqara_extra")
        code, out, err = self.run_main("start", "--tag", BETA_TAG)
        self.assertEqual(code, 0, err)
        with open(self.beta_file("BRIEF.md"), encoding="utf-8") as handle:
            brief = handle.read()
        self.assertIn(
            "Fetch the 3 packages of the release (aqara_extra.c4z, aqara_matter.c4z and aqara_second.c4z)",
            brief,
        )
        self.assertIn("pick all 3 files from `C:\\c4-aqara\\drivers\\v1.1-beta.1\\` at once", brief)

    def test_start_refuses_drivers_that_are_not_the_releases(self):
        for drivers in (
            "aqara_matter",
            "aqara_matter aqara_second aqara_extra",
            "aqara_matter aqara_lamp",
        ):
            with self.subTest(drivers=drivers):
                self.write_house(drivers=drivers)
                before = len(self.gh.calls)
                code, out, err = self.run_main("start", "--tag", BETA_TAG)
                self.assertEqual(code, 1)
                self.assertIn("deploy/house.yaml names the drivers %s, but" % " ".join(sorted(drivers.split())), err)
                self.assertIn("v1.1-beta.1 carries aqara_matter.c4z, aqara_second.c4z", err)
                downloads = [args for args, _ in self.gh.calls[before:] if args[:2] == ["release", "download"]]
                self.assertEqual(len(downloads), 1, "only manifest.json and SHA256SUMS.txt are downloaded")
        self.assertEqual(self.gh.api_calls("POST", "deployments"), [])

    def test_online_checks_refuse_drivers_that_are_not_the_releases(self):
        self.write_house(drivers="aqara_matter")
        self.assertEqual(self.run_main("validate")[0], 0)  # offline only the form is checked
        for argv in (("validate", "--online"),):
            with self.subTest(argv=argv):
                code, out, err = self.run_main(*argv)
                self.assertEqual(code, 1)
                self.assertIn("names the drivers aqara_matter, but the release v1.1-beta.1", err)

    def test_record_a_prerelease(self):
        code, out, err = self.run_main(
            "record", "--tag", BETA_TAG, "--build", str(BETA_BUILD), "--at", AT, "--note", "installed by hand"
        )
        self.assertEqual(code, 0, err)
        deployment = self.gh.deployments[max(self.gh.deployments)]
        self.assertEqual(deployment["ref"], BETA_TAG)
        self.assertEqual(deployment["payload"]["commit"], BETA_COMMIT)
        self.assertEqual(
            deployment["payload"]["packages"], {name: sha(data) for name, data in BETA_PACKAGE_BYTES.items()}
        )
        self.assertIn("current: v1.1-beta.1 build 57", out)

    def test_done_refuses_when_the_release_gained_a_package(self):
        self.assertEqual(self.run_main("start", "--tag", BETA_TAG)[0], 0)
        more = dict(BETA_PACKAGE_BYTES, **{"aqara_extra.c4z": b"extra package bytes"})
        manifest = manifest_for(build=BETA_BUILD, tag=BETA_TAG, commit=BETA_COMMIT, packages=more)
        self.gh.assets[BETA_TAG]["manifest.json"] = json.dumps(manifest).encode()
        code, out, err = self.run_main("done")
        self.assertEqual(code, 1)
        self.assertIn("the release v1.1-beta.1 replaced aqara_extra.c4z after start", err)


if __name__ == "__main__":
    unittest.main()
