; SPDX-License-Identifier: GPL-2.0-or-later
; Copyright (C) 2026 JimmeYoumu
SettingsSizingDone(wParam, lParam, msg, hwnd) {
    global WT
    if IsSet(WT) && WT.settings && hwnd = WT.settings.Hwnd
        SetTimer(FitSettingsToWorkArea, -1)
}

FitSettingsToWorkArea() {
    global WT
    if !IsSet(WT) || !WT.settings || !DllCall("IsWindowVisible", "Ptr", WT.settings.Hwnd)
        return
    hwnd := WT.settings.Hwnd, target := "ahk_id " hwnd
    ResetSettingsViewport()
    WT.settings.GetClientPos(,, &clientW, &clientH)
    WinGetPos(&x, &y, &currentWidth, &currentHeight, target)
    width := currentWidth + SettingsScale(528 - clientW)
    height := currentHeight + SettingsScale(WTSettingsLayout.pageHeights[WT.tabs.Value] - clientH)
    if GetWorkArea(hwnd, &left, &top, &right, &bottom) {
        ; 只缺高度时给垂直滚动条留宽，避免无谓增加横向滚动。
        if height > bottom - top
            width += DllCall("GetSystemMetrics", "Int", 2)
        if width > right - left
            height += DllCall("GetSystemMetrics", "Int", 3)
        fittedWidth := Min(width, right - left), fittedHeight := Min(height, bottom - top)
        fittedX := Min(Max(x, left), right - fittedWidth), fittedY := Min(Max(y, top), bottom - fittedHeight)
        if fittedX != x || fittedY != y || fittedWidth != currentWidth || fittedHeight != currentHeight
            WinMove(fittedX, fittedY, fittedWidth, fittedHeight, target)
    }
    LayoutSettingsViewport()
}

LayoutSettingsViewport() {
    global WT
    hwnd := WT.settings.Hwnd, page := WT.tabs.Value
    height := WTSettingsLayout.pageHeights[page]
    WT.settings.GetClientPos(,, &w, &h)
    if w < 528 || h < height {
        ; 键盘焦点移出可见区域时即使鼠标在窗口外也要跟随。
        WT.hintRunning := true
        SetTimer(SettingsHint, 60)
        ; 一根滚动条可能使另一方向的空间也不足。
        Loop 2 {
            DllCall("ShowScrollBar", "Ptr", hwnd, "Int", 0, "Int", w < 528)
            DllCall("ShowScrollBar", "Ptr", hwnd, "Int", 1, "Int", h < height)
            WT.settings.GetClientPos(,, &w, &h)
        }
        items := []
        for ctrl in WT.pageControls[page] {
            footer := page = 1 && (ctrl = WT.restoreSelectedButton || ctrl = WT.restoreAllButton || ctrl = WT.summary)
            items.Push(ViewportItem(ctrl, footer))
        }
        for ctrl in [WT.closeButton, WT.keyStatus, WT.configButtons*]
            items.Push(ViewportItem(ctrl, true))
        items.Push(ViewportItem(WT.tabs, false))
        WT.viewport := {items: items, x: 0, y: 0, maxX: Max(0,528-w), maxY: Max(0,height-h),
            h: h, page: page, focus: 0}
        for axis, size in [528, height] {
            visible := axis = 1 ? w : h
            if visible >= size
                continue
            info := Buffer(28, 0)
            NumPut("UInt", 28, "UInt", 7, "Int", 0, "Int", size-1, "UInt", visible, info)
            DllCall("SetScrollInfo", "Ptr", hwnd, "Int", axis-1, "Ptr", info, "Int", true)
        }
        MoveSettingsViewport(0, 0)
    }
    SizeSettingsFrame(Max(1, Min(height,h) - WTSettingsLayout.frameBottomMargin - WTSettingsLayout.frameTop))
}

ViewportItem(ctrl, footer) {
    ctrl.GetPos(&x, &y, &w, &h)
    return {ctrl: ctrl, x: x, y: y, w: w, h: h, footer: footer}
}

ResetSettingsViewport() {
    global WT
    if !HasProp(WT, "viewport") || !WT.viewport
        return
    for item in WT.viewport.items {
        item.ctrl.Move(item.x, item.y)
        DllCall("SetWindowRgn", "Ptr", item.ctrl.Hwnd, "Ptr", 0, "Int", false)
    }
    WT.viewport := 0
    DllCall("ShowScrollBar", "Ptr", WT.settings.Hwnd, "Int", 3, "Int", false)
}

MoveSettingsViewport(x, y) {
    global WT
    v := WT.viewport
    v.x := Min(v.maxX, Max(0,x)), v.y := Min(v.maxY, Max(0,y))
    top := WTSettingsLayout.frameTop, bottom := SettingsFooterTop(v.page) - v.maxY
    for item in v.items {
        cy := item.y - (item.footer ? v.maxY : item.ctrl = WT.tabs ? 0 : v.y)
        item.ctrl.Move(item.x - v.x, cy)
        if item.footer || item.ctrl = WT.tabs
            continue
        ; 区域交给系统持有，避免滚动的内容盖住标签与固定页脚。
        start := Max(0,top-cy), end := Max(start,Min(item.h,bottom-cy))
        region := DllCall("CreateRectRgn", "Int", 0, "Int", SettingsScale(start),
            "Int", SettingsScale(item.w), "Int", SettingsScale(end), "Ptr")
        if !DllCall("SetWindowRgn", "Ptr", item.ctrl.Hwnd, "Ptr", region, "Int", true)
            DllCall("DeleteObject", "Ptr", region)
    }
    for axis, pos in [v.x,v.y]
        DllCall("SetScrollPos", "Ptr", WT.settings.Hwnd, "Int", axis-1, "Int", pos, "Int", true)
}

SettingsScroll(wp, lp, msg, hwnd) {
    global WT
    if lp || !HasProp(WT, "viewport") || !WT.viewport || hwnd != WT.settings.Hwnd
        return
    v := WT.viewport, horizontal := msg = 0x114
    pos := horizontal ? v.x : v.y, limit := horizontal ? v.maxX : v.maxY
    step := horizontal ? 100 : Max(23,v.h-90)
    switch wp & 0xFFFF {
        case 0: pos -= 23
        case 1: pos += 23
        case 2: pos -= step
        case 3: pos += step
        case 4,5: pos := wp >> 16
        case 6: pos := 0
        case 7: pos := limit
        default: return
    }
    MoveSettingsViewport(horizontal ? pos : v.x, horizontal ? v.y : pos)
    return 0
}

SettingsWheel(wp, lp, msg, hwnd) {
    global WT
    if !HasProp(WT, "viewport") || !WT.viewport || !WT.viewport.maxY || hwnd != WT.settings.Hwnd
        return
    v := WT.viewport
    MoveSettingsViewport(v.x, v.y + ((wp >> 16) & 0x8000 ? 46 : -46))
    return 0
}

RevealSettingsFocus() {
    global WT
    if !HasProp(WT, "viewport") || !WT.viewport
        return
    v := WT.viewport, focus := DllCall("GetFocus", "Ptr")
    if focus = v.focus
        return
    v.focus := focus
    for item in v.items {
        if item.ctrl.Hwnd != focus
            continue
        x := Min(item.x, Max(v.x,item.x + item.w - (528-v.maxX)))
        y := item.footer || item.ctrl = WT.tabs ? v.y
            : Min(item.y-WTSettingsLayout.frameTop, Max(v.y,item.y+item.h-SettingsFooterTop(v.page)+v.maxY))
        MoveSettingsViewport(x,y)
        break
    }
}
