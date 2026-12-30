#!/usr/bin/env python3
"""Ensure GrandSlam app identity headers (-20970 sign-in fix) in SideSign.

Upstream LiveContainer/SideSign 7167e5d (2026-12-29, BariStore fix) already
sends X-Apple-I-Client-Bundle-Id / X-Apple-Client-App-Name, so on that or
newer sources this script is a no-op. On older sources it applies the
equivalent fix from SideStore/SideSign PR #15 (yololippy).

git apply in the SideStore superproject cannot patch files inside the
Dependencies/SideSign submodule, so the Makefile build target runs this
script first. Exact-string replacements, idempotent, fails loudly on any
partial/unexpected state, and writes nothing unless every edit applies.
"""
import pathlib, sys

ROOT = pathlib.Path("Dependencies/SideSign")

EDITS = {
    "Sources/Constants.swift": [(
        '        public static let userAgent      = "AuthKit/1 (Macintosh; OS X 26.6) (com.apple.dt.Xcode/26.0)"\n',
        '        public static let userAgent      = "AuthKit/1 (Macintosh; OS X 26.6) (com.apple.dt.Xcode/26.0)"\n'
        '        public static let clientBundleID = "com.SideStore.SideStore"\n'
        '        public static let clientAppName  = "SideStore"\n',
    )],
    "Sources/SideSignHeaders.swift": [
        (
            "        public var authApp: String\n        public var userAgent: String\n",
            "        public var authApp: String\n        public var userAgent: String\n"
            "        public var clientBundleID: String\n        public var clientAppName: String\n",
        ),
        (
            "            authApp: String = Constants.GrandSlam.authApp,\n"
            "            userAgent: String = Constants.GrandSlam.userAgent\n"
            "        ) {\n"
            "            self.service = service\n"
            "            self.headerVersion = headerVersion\n"
            "            self.authApp = authApp\n"
            "            self.userAgent = userAgent\n"
            "        }\n",
            "            authApp: String = Constants.GrandSlam.authApp,\n"
            "            userAgent: String = Constants.GrandSlam.userAgent,\n"
            "            clientBundleID: String = Constants.GrandSlam.clientBundleID,\n"
            "            clientAppName: String = Constants.GrandSlam.clientAppName\n"
            "        ) {\n"
            "            self.service = service\n"
            "            self.headerVersion = headerVersion\n"
            "            self.authApp = authApp\n"
            "            self.userAgent = userAgent\n"
            "            self.clientBundleID = clientBundleID\n"
            "            self.clientAppName = clientAppName\n"
            "        }\n"
            "\n"
            "        private enum CodingKeys: String, CodingKey {\n"
            "            case service, headerVersion, authApp, userAgent, clientBundleID, clientAppName\n"
            "        }\n"
            "\n"
            "        public init(from decoder: Decoder) throws {\n"
            "            let container = try decoder.container(keyedBy: CodingKeys.self)\n"
            "            self.service = try container.decodeIfPresent(String.self, forKey: .service) ?? Constants.GrandSlam.service\n"
            "            self.headerVersion = try container.decodeIfPresent(String.self, forKey: .headerVersion) ?? Constants.GrandSlam.headerVersion\n"
            "            self.authApp = try container.decodeIfPresent(String.self, forKey: .authApp) ?? Constants.GrandSlam.authApp\n"
            "            self.userAgent = try container.decodeIfPresent(String.self, forKey: .userAgent) ?? Constants.GrandSlam.userAgent\n"
            "            self.clientBundleID = try container.decodeIfPresent(String.self, forKey: .clientBundleID) ?? Constants.GrandSlam.clientBundleID\n"
            "            self.clientAppName = try container.decodeIfPresent(String.self, forKey: .clientAppName) ?? Constants.GrandSlam.clientAppName\n"
            "        }\n",
        ),
    ],
    "Sources/DeveloperPortal/Authentication.swift": [(
        "        let headers: [String: String] = [\n"
        '            "Content-Type": "text/x-xml-plist",\n'
        '            "X-MMe-Client-Info": anisetteData.clientInfo,\n'
        '            "Accept": "*/*",\n'
        '            "User-Agent": h.grandSlam.userAgent,\n'
        '            "Connection": "close"\n'
        "        ]\n"
        "        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }\n",
        "        var headers: [String: String] = [\n"
        '            "Content-Type": "text/x-xml-plist",\n'
        '            "X-MMe-Client-Info": anisetteData.clientInfo,\n'
        '            "Accept": "*/*",\n'
        '            "User-Agent": h.grandSlam.userAgent,\n'
        '            "Connection": "close"\n'
        "        ]\n"
        "        if !h.grandSlam.clientBundleID.isEmpty {\n"
        '            headers["X-Apple-I-Client-Bundle-Id"] = h.grandSlam.clientBundleID\n'
        "        }\n"
        "        if !h.grandSlam.clientAppName.isEmpty {\n"
        '            headers["X-Apple-Client-App-Name"] = h.grandSlam.clientAppName\n'
        "        }\n"
        "        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }\n",
    )],
}

AUTH_REL = "Sources/DeveloperPortal/Authentication.swift"
CONST_REL = "Sources/Constants.swift"
HEADERS = ("X-Apple-I-Client-Bundle-Id", "X-Apple-Client-App-Name")
CONST_DEFS = ("static let clientBundleID", "static let clientAppName")

texts = {}
for rel in EDITS:
    p = ROOT / rel
    if not p.is_file():
        sys.exit(f"apply_sidesign_fix: missing {p}")
    texts[rel] = p.read_text()

auth = texts[AUTH_REL]
const = texts[CONST_REL]
header_hits = [h for h in HEADERS if h in auth]
const_counts = {d: const.count(d) for d in CONST_DEFS}

if len(header_hits) == len(HEADERS):
    # Upstream fix (SideSign >= 7167e5d) or our own previous run: no-op,
    # but refuse a state with duplicated constant definitions.
    dup = [d for d, n in const_counts.items() if n > 1]
    if dup:
        sys.exit(f"apply_sidesign_fix: duplicated definitions {dup} in {CONST_REL}")
    print("SideSign -20970 fix already present upstream; no-op")
    sys.exit(0)

if header_hits or any(const_counts.values()):
    sys.exit(
        "apply_sidesign_fix: partial/unexpected SideSign state "
        f"(headers present: {header_hits}, constant definitions: {const_counts}); "
        "refusing to half-patch"
    )

# Old SideSign: compute every edit in memory first so a pattern mismatch
# leaves all files untouched.
patched = {}
for rel, edits in EDITS.items():
    text = texts[rel]
    for old, new in edits:
        if text.count(old) != 1:
            sys.exit(f"apply_sidesign_fix: pattern not found exactly once in {rel}")
        text = text.replace(old, new)
    patched[rel] = text

for rel, text in patched.items():
    (ROOT / rel).write_text(text)
    print(f"patched {rel}")

auth = patched[AUTH_REL]
assert all(h in auth for h in HEADERS)
print("SideSign -20970 fix applied")
