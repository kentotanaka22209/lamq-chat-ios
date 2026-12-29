#!/usr/bin/env python3
"""Apply SideSign PR #15 (yololippy): GrandSlam app identity headers.

git apply in the SideStore superproject cannot patch files inside the
Dependencies/SideSign submodule, so the Makefile build target runs this
script first. Exact-string replacements, idempotent, fails loudly.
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

for rel, edits in EDITS.items():
    p = ROOT / rel
    text = p.read_text()
    for old, new in edits:
        if new in text:
            continue
        if text.count(old) != 1:
            sys.exit(f"apply_sidesign_fix: pattern not found exactly once in {rel}")
        text = text.replace(old, new)
    p.write_text(text)
    print(f"patched {rel}")

auth = (ROOT / "Sources/DeveloperPortal/Authentication.swift").read_text()
assert "X-Apple-I-Client-Bundle-Id" in auth and "X-Apple-Client-App-Name" in auth
print("SideSign -20970 fix applied")
