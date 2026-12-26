"""Re-issue the self-signed test provisioning profiles from Telegram-iOS with a later expiry date."""
import datetime
import glob
import os
import plistlib
import subprocess
import sys
import tempfile

OPENSSL = "/usr/bin/openssl"


def run(args, data=None):
    return subprocess.run([OPENSSL] + args, input=data, capture_output=True, check=True).stdout


def main(root):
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
            signed = run(["smime", "-sign", "-binary", "-nodetach", "-outform", "der",
                          "-signer", key_path, "-inkey", key_path], plistlib.dumps(plist))
            with open(path, "wb") as f:
                f.write(signed)
            print("Renewed", os.path.basename(path))


if __name__ == "__main__":
    main(sys.argv[1])
