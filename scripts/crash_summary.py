#!/usr/bin/env python3
"""Prints the useful part of a crash report: the reason and the stack that crashed."""
import json
import sys

with open(sys.argv[1]) as file:
    file.readline()
    report = json.load(file)

print("exception:", report.get("exception"))
print("termination:", report.get("termination"))
print("messages:", report.get("asi"))
images = report.get("usedImages", [])


def show(frames):
    for frame in frames[:40]:
        image = images[frame["imageIndex"]].get("name", "?") if "imageIndex" in frame else "?"
        line = f" {frame['sourceFile']}:{frame.get('sourceLine')}" if "sourceFile" in frame else ""
        print(f"  {image}  {frame.get('symbol', '?')}{line}")


print("thrown from:")
show(report.get("lastExceptionBacktrace", []))
print("crashed thread:")
for thread in report.get("threads", []):
    if thread.get("triggered"):
        show(thread.get("frames", []))
