"""Create the C++ editing workloads in a new local Git repository."""
import argparse
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
import performance


def functions(count):
    lines = ['#include "shared.hpp"', '// κόσμος   編集  café', 'int point(int x) { return x + 1; }', '']
    for i in range((count - len(lines)) // 5):
        lines.extend([f'int transform{i}(int input) {{', f'    auto y = bump<int>(input, {i});',
                      '    return y + 10;', '}', ''])
    return lines + ['// generated padding'] * (count - len(lines))


def encode(lines):
    # Keep the byte thresholds identical on Windows and Unix.
    return ('\n'.join(lines) + '\n').encode('utf-8')


def generate(root, index, *, env=None):
    root.mkdir()
    env = performance.git_environment(env)

    def write(name, lines):
        (root / name).write_bytes(encode(lines))

    write('shared.hpp', ['#pragma once',
                         'template<typename T> constexpr T bump(T value, int delta) { return value + delta; }'])
    for count in (100, 1000, 5000, 8346, 10000, 20000):
        write(f'src{count}.cpp', functions(count))

    write('giant.cpp', ['int count(int x) {'] +
          [f'    x += {i};' for i in range(9997)] + ['    return x;', '}'])
    write('switch.cpp', ['int classify(int x) {', '    switch (x) {'] +
          [f'    case {i}: return {i + 1};' for i in range(9995)] + ['    default: return -1;', '    }', '}'])
    header = ['#pragma once', '#include "shared.hpp"']
    for i in range(1000):
        header.extend([f'template <class T, int N = {i}>', f'struct Box{i} {{', '    T value;',
                       '    T step() { return bump<T>(value, N); }', '};'])
    write('templates.hpp', header)
    values = ','.join(map(str, range(25000)))
    write('long.cpp', ['int x;', 'static const int values[] = {' + values + '};', 'int y;'])
    write('nested.cpp', ['int nested(int x) {', '    return ' + '(x + ' * 180 + '9' + ')' * 180 + ';', '}'])
    write('unicode.cpp', ['// 診断のテスト'] + [f'int café{i} = {i}; // π 🐘' for i in range(4999)])
    write('diag.cpp', functions(5000))

    # Pad with 120-byte comments and a final comment of variable length.
    for size in (1048575, 1048576, 1048577, 2400000):
        lines = functions(10000)
        remaining = size - len(encode(lines))
        blocks = remaining // 120 - 1
        lines.extend(f'//{i:0117d}' for i in range(blocks))
        lines.append('//' + '_' * (remaining - blocks * 120 - 3))
        write(f'gen{size}.cpp', lines)

    files = sorted(p.name for p in root.glob('*.cpp'))
    if index:
        (root / 'units').mkdir()
        for i in range(7223 - len(files)):
            name = f'units/u{i}.cpp'
            write(name, ['#include "../shared.hpp"', f'int test{i}(int x) {{ return bump(x,{i}); }}'])
            files.append(name)
    commands = [dict(directory=str(root), file=name, arguments=['clang++', '-std=c++20', '-c', name])
                for name in files]
    (root / 'compile_commands.json').write_text(json.dumps(commands), encoding='utf-8')

    def git(*args):
        subprocess.run(['git', '-c', 'core.autocrlf=false', '-c', 'core.hooksPath=.disabled', *args],
                       cwd=root, check=True, env=env, timeout=90)

    git('init', '-q')
    git('add', '*.cpp', '*.hpp')
    git('-c', 'user.name=Fixture', '-c', 'user.email=test@example.org',
        'commit', '--no-gpg-sign', '-qm', 'Generated test sources')
    write('diag.cpp', [f'int bad{i} = missing;' if i % 100 == 0 else line
                       for i, line in enumerate(functions(5000))])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path, help='new directory with an existing parent')
    parser.add_argument('--index', action='store_true', help='expand to 7,223 translation units')
    args = parser.parse_args()
    generate(args.directory.resolve(), args.index)
