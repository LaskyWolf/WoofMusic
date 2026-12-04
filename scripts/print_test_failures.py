"""Print each failed test and its messages from `xcresulttool get test-results tests` JSON on stdin.

Usage: xcrun xcresulttool get test-results tests --path R.xcresult | python3 scripts/print_test_failures.py
"""
import json
import sys


def failures(node, path=()):
    name = node.get("name", "")
    if node.get("nodeType") == "Test Case" and node.get("result") == "Failed":
        messages = [child.get("name", "") for child in node.get("children", [])]
        yield " / ".join(path + (name,)), messages
    for child in node.get("children", []):
        yield from failures(child, path + (name,) if node.get("nodeType") == "Test Suite" else path)


def report(data):
    lines = []
    for test in data.get("testNodes", []):
        for name, messages in failures(test):
            lines.append(f"FAILED {name}")
            lines += [f"    {m}" for m in messages]
    return lines


if __name__ == "__main__":
    # Control: a failed case inside a suite is printed with its message.
    sample = {"testNodes": [{"nodeType": "Test Plan", "name": "P", "children": [{"nodeType": "Test Suite", "name": "S", "children": [
        {"nodeType": "Test Case", "name": "t()", "result": "Failed", "children": [{"nodeType": "Failure Message", "name": "boom"}]},
        {"nodeType": "Test Case", "name": "ok()", "result": "Passed"}]}]}]}
    assert report(sample) == ["FAILED S / t()", "    boom"], report(sample)
    print("\n".join(report(json.load(sys.stdin))) or "No failed test cases in the result bundle.")
