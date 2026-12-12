#!/usr/bin/env python3
"""Verify compiled libdatetime.so Simplified Chinese date/time formatting."""

import ctypes
import locale
import sys


def main() -> int:
    so_path = sys.argv[1] if len(sys.argv) > 1 else "/usr/lib/wingpanel-9/libdatetime.so"

    glib = ctypes.CDLL("libglib-2.0.so.0")
    lib = ctypes.CDLL(so_path)

    glib.g_date_time_new_local.argtypes = [
        ctypes.c_int, ctypes.c_int, ctypes.c_int,
        ctypes.c_int, ctypes.c_int, ctypes.c_double,
    ]
    glib.g_date_time_new_local.restype = ctypes.c_void_p
    glib.g_date_time_unref.argtypes = [ctypes.c_void_p]
    glib.g_free.argtypes = [ctypes.c_void_p]

    lib.date_time_widgets_panel_label_format_zh_date.argtypes = [ctypes.c_void_p, ctypes.c_bool]
    lib.date_time_widgets_panel_label_format_zh_date.restype = ctypes.c_void_p

    lib.date_time_widgets_panel_label_format_zh_time.argtypes = [
        ctypes.c_void_p, ctypes.c_bool, ctypes.c_bool,
    ]
    lib.date_time_widgets_panel_label_format_zh_time.restype = ctypes.c_void_p

    lib.date_time_widgets_panel_label_is_chinese_locale.argtypes = []
    lib.date_time_widgets_panel_label_is_chinese_locale.restype = ctypes.c_bool

    def call_str(fn, *args) -> str:
        ptr = fn(*args)
        val = ctypes.cast(ptr, ctypes.c_char_p).value.decode("utf-8")
        glib.g_free(ptr)
        return val

    locale.setlocale(locale.LC_ALL, "zh_CN.UTF-8")
    assert lib.date_time_widgets_panel_label_is_chinese_locale() is True

    try:
        locale.setlocale(locale.LC_ALL, "en_US.UTF-8")
        assert lib.date_time_widgets_panel_label_is_chinese_locale() is False
    except locale.Error:
        pass
    locale.setlocale(locale.LC_ALL, "zh_CN.UTF-8")

    # Test key periods (2026-12-13 is Sunday)
    cases = [
        (2026, 12, 13, 0, 15, 5, "12月13日, 周日", "0:15 凌晨", "0:15:05 凌晨", "00:15"),
        (2026, 12, 13, 4, 20, 0, "12月13日, 周日", "4:20 凌晨", "4:20:00 凌晨", "04:20"),
        (2026, 12, 13, 7, 30, 9, "12月13日, 周日", "7:30 早上", "7:30:09 早上", "07:30"),
        (2026, 12, 13, 10, 0, 30, "12月13日, 周日", "10:00 上午", "10:00:30 上午", "10:00"),
        (2026, 12, 13, 12, 30, 0, "12月13日, 周日", "12:30 中午", "12:30:00 中午", "12:30"),
        (2026, 12, 13, 15, 45, 12, "12月13日, 周日", "3:45 下午", "3:45:12 下午", "15:45"),
        (2026, 12, 13, 21, 10, 59, "12月13日, 周日", "9:10 晚上", "9:10:59 晚上", "21:10"),
    ]

    for y, m, d, hour, minute, second, exp_date, exp_12, exp_12s, exp_24 in cases:
        dt = glib.g_date_time_new_local(y, m, d, hour, minute, float(second))
        got_date = call_str(lib.date_time_widgets_panel_label_format_zh_date, dt, True)
        got_date_nowd = call_str(lib.date_time_widgets_panel_label_format_zh_date, dt, False)
        got_12 = call_str(lib.date_time_widgets_panel_label_format_zh_time, dt, True, False)
        got_12s = call_str(lib.date_time_widgets_panel_label_format_zh_time, dt, True, True)
        got_24 = call_str(lib.date_time_widgets_panel_label_format_zh_time, dt, False, False)
        glib.g_date_time_unref(dt)

        assert got_date == exp_date, f"date mismatch: {got_date!r} != {exp_date!r}"
        assert got_date_nowd == f"{m}月{d}日", f"no-weekday mismatch: {got_date_nowd!r}"
        assert got_12 == exp_12, f"12h mismatch: {got_12!r} != {exp_12!r}"
        assert got_12s == exp_12s, f"12h+sec mismatch: {got_12s!r} != {exp_12s!r}"
        assert got_24 == exp_24, f"24h mismatch: {got_24!r} != {exp_24!r}"
        print(f"  OK {hour:02d}:{minute:02d} -> {got_date} {got_12}  (sec: {got_12s}, 24h: {got_24})")

    # Test all 7 weekdays (2026-12-07 Mon .. 2026-12-13 Sun)
    for idx, wd in enumerate(["周一", "周二", "周三", "周四", "周五", "周六", "周日"]):
        day = 7 + idx
        dt = glib.g_date_time_new_local(2026, 12, day, 9, 0, 0.0)
        got = call_str(lib.date_time_widgets_panel_label_format_zh_date, dt, True)
        glib.g_date_time_unref(dt)
        assert got == f"12月{day}日, {wd}", f"weekday mismatch: {got!r}"

    print(f"All assertions passed for {so_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
