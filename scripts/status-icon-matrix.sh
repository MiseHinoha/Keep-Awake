#!/bin/sh
# 矩阵探针：6 个项目、每个只差一个属性，用来定位「为什么只有我们的图标挂在焦点屏上」。
# 判读方法写在 status-icon-matrix.swift 顶部；跑起来后请把焦点切到外接屏，看内置屏那条顶栏
# 还剩哪几个符号（火焰 / 太阳 / 水滴 / 叶子 / 闪电 / 纸飞机）。
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT INT TERM

cp "${ROOT}/scripts/status-icon-matrix.swift" "${TMP}/main.swift"
/usr/bin/swiftc -O "${ROOT}/Sources/App/StatusIcon.swift" "${TMP}/main.swift" -o "${TMP}/status-icon-matrix"

"${TMP}/status-icon-matrix" "$@"
