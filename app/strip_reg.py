#!/usr/bin/env python3
"""Removes the integration_test registration from the generated plugin registrant.

`integration_test` is a dev dependency, so Flutter's plugin generator writes a
registration for it, but the release build has no such class on its classpath
and fails to compile. This drops that one try/catch block and leaves every other
plugin alone. Run it after `flutter assemble` and before the Gradle step.

The file is generated, so this is a build step rather than an edit: the tool
rewrites GeneratedPluginRegistrant.java on the next build and this runs again.
"""
import pathlib
import sys

PATH = pathlib.Path('android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java')


def main() -> int:
    source = PATH.read_text()
    if 'integration_test' not in source:
        print('nothing to strip')
        return 0
    lines = source.split('\n')
    kept = []
    index = 0
    removed = 0
    while index < len(lines):
        line = lines[index]
        if line.strip() == 'try {' and any('integration_test' in following for following in lines[index:index + 5]):
            cursor = index + 1
            while cursor < len(lines) and lines[cursor] != '    }':
                cursor += 1
            index = cursor + 1
            removed += 1
            continue
        kept.append(line)
        index += 1
    if removed != 1:
        print(f'expected one integration_test block, removed {removed}', file=sys.stderr)
        return 1
    PATH.write_text('\n'.join(kept))
    print('stripped integration_test')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
