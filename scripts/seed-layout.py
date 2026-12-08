#!/usr/bin/env python3
"""Adds a made-up layout to a test paneler.json, so the Layouts page has a card
to draw in screenshots. Only for a throwaway PANELER_HOME: it moves no window.
Usage: seed-layout.py <paneler.json> <display key>"""
import json
import sys

path, key = sys.argv[1], sys.argv[2]
with open(path) as f:
    config = json.load(f)
config["layouts"] = [{
    "id": "desk", "name": "Desk", "shortcut": "ctrl+opt+cmd+l", "auto": True, "screens": [key],
    "windows": [
        {"app": "com.google.Chrome", "appName": "Chrome", "display": key, "x": 0, "y": 0, "w": 1100, "h": 1000, "desktop": 1},
        {"app": "com.apple.MobileSMS", "appName": "Messages", "display": key, "x": 1100, "y": 0, "w": 500, "h": 1000, "desktop": 1},
        {"app": "com.apple.Notes", "appName": "Notes", "display": key, "x": 400, "y": 200, "w": 600, "h": 500, "desktop": 2},
    ],
}]
with open(path, "w") as f:
    json.dump(config, f, indent=2)
