#!/bin/sh
# 对照实验：drawingHandler 延迟绘制 vs 预渲染位图 —— 多屏时谁会在「非焦点屏」上消失。
#
# 什么时候需要跑：
#   有人报「顶栏图标在某块屏上不见了」，而菜单还点得开 —— 先跑这个，别先猜。
#   单屏跑没有意义：两条顶栏不存在，它只会打出两串像素数与「屏幕数=1」。
#
# 跑起来之后要做的动作（探针自己不会做，涉及切焦点）：
#   把焦点 / 鼠标在外接屏和内置屏之间来回切几次，然后看**不在焦点**的那块屏顶栏：
#     只有月亮（A，drawingHandler）不在 → 空壳图是根因
#     月亮和咖啡杯都不在               → 不是图的问题，可能是项目本身需要重建
#     两个都在                         → 这条路径已不是当前问题
#
# 参数：秒数（默认 30）。日志留在终端里，退出时两个探针项目会自己撤掉。
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT INT TERM

cp "${ROOT}/scripts/status-icon-abtest.swift" "${TMP}/main.swift"
/usr/bin/swiftc -O "${ROOT}/Sources/App/StatusIcon.swift" "${TMP}/main.swift" -o "${TMP}/status-icon-abtest"

echo "屏幕数 = $(system_profiler SPDisplaysDataType 2>/dev/null | grep -c 'Resolution:')（单屏时这条实验没有意义）"
"${TMP}/status-icon-abtest" "$@"
