"""Re-issue the self-signed test provisioning profiles from Telegram-iOS: push the
expiry date out, and rewrite every bundle-id-derived entitlement to a bundle id
that is NOT the real Telegram app's (ph.telegra.Telegraph). Using the real one
makes the build quietly turn on Apple Pay / CarPlay entitlements the self-signed
profile was never actually granted, and can collide with the real app on a
device that also has it installed.
"""
import datetime
import glob
import json
import os
import plistlib
import subprocess
import sys
import tempfile

OPENSSL = "/usr/bin/openssl"
OLD_BUNDLE_ID = "ph.telegra.Telegraph"


def run(args, data=None):
    return subprocess.run([OPENSSL] + args, input=data, capture_output=True, check=True).stdout


def rewrite_bundle_id(value, new_bundle_id):
    """Replace OLD_BUNDLE_ID anywhere it appears inside an entitlement value,
    whatever shape that value is (string, list, dict)."""
    if isinstance(value, str):
        return value.replace(OLD_BUNDLE_ID, new_bundle_id)
    if isinstance(value, list):
        return [rewrite_bundle_id(item, new_bundle_id) for item in value]
    if isinstance(value, dict):
        return {key: rewrite_bundle_id(item, new_bundle_id) for key, item in value.items()}
    return value


def main(root, new_bundle_id):
    p12 = os.path.join(root, "certs", "SelfSigned.p12")
    base = ["pkcs12", "-in", p12, "-passin", "pass:", "-nodes"]
    try:
        pem = run(base)
    except subprocess.CalledProcessError:
        pem = run(base + ["-legacy"])

    with tempfile.TemporaryDirectory() as tmp:
        key_path = os.path.join(tmp, "identity.pem")
        with open(key_path, "wb") as f:
            f.write(pem)
        profiles = glob.glob(os.path.join(root, "profiles", "*.mobileprovision"))
        if not profiles:
            sys.exit("No provisioning profiles found")
        for path in profiles:
            plist = plistlib.loads(run(["smime", "-verify", "-noverify", "-inform", "der", "-in", path]))
            plist["ExpirationDate"] = datetime.datetime(2029, 1, 1)
            plist.pop("DER-Encoded-Profile", None)
            plist["Entitlements"] = rewrite_bundle_id(plist["Entitlements"], new_bundle_id)
            for key in ("Name", "AppIDName"):
                if key in plist:
                    plist[key] = rewrite_bundle_id(plist[key], new_bundle_id)
            signed = run(["smime", "-sign", "-binary", "-nodetach", "-outform", "der",
                          "-signer", key_path, "-inkey", key_path], plistlib.dumps(plist))
            with open(path, "wb") as f:
                f.write(signed)
            print("Renewed", os.path.basename(path))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: renew_profiles.py <fake-codesigning dir> <new bundle id>")
    main(sys.argv[1], sys.argv[2])
