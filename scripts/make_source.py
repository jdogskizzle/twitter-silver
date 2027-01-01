#!/usr/bin/env python3
"""Writes the source that SideStore, AltStore and LiveContainer read for updates.

Usage: make_source.py VERSION BUILD IPA OUTPUT
"""
import datetime
import json
import os
import sys

REPO = "https://github.com/jdogskizzle/twitter-silver"
ICON = ("https://raw.githubusercontent.com/jdogskizzle/twitter-silver/main/"
        "TwitterSilver/Assets.xcassets/AppIcon.appiconset/icon.png")

version, build, ipa, output = sys.argv[1:]
date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
size = os.path.getsize(ipa)
download = f"{REPO}/releases/download/v{version}/{os.path.basename(ipa)}"
notes = os.environ.get("NOTES", "").strip() or "Latest build."
description = "A native Twitter client that reads the site through your own login."

source = {
    "name": "Twitter Silver",
    "identifier": "com.jdogskizzle.twittersilver.source",
    "subtitle": "Twitter, with the bird.",
    "website": REPO,
    "iconURL": ICON,
    "tintColor": "#1DA1F2",
    "apps": [{
        "name": "Twitter",
        "bundleIdentifier": "com.jdogskizzle.twittersilver",
        "developerName": "jdogskizzle",
        "subtitle": "Twitter, with the bird.",
        "localizedDescription": description,
        "iconURL": ICON,
        "tintColor": "#1DA1F2",
        "category": "social",
        "screenshots": [f"{REPO}/releases/download/v{version}/{name}.png" for name in ("home", "tweet", "profile")],
        "versions": [{
            "version": version,
            "buildVersion": build,
            "date": date,
            "localizedDescription": notes,
            "downloadURL": download,
            "size": size,
            "minOSVersion": "27.0",
        }],
        "appPermissions": {"entitlements": [], "privacy": {}},
        # The older format, which some installers still read.
        "version": version,
        "versionDate": date,
        "versionDescription": notes,
        "downloadURL": download,
        "size": size,
    }],
    "news": [],
}

with open(output, "w") as file:
    json.dump(source, file, indent=2)
