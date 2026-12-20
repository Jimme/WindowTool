; SPDX-License-Identifier: GPL-2.0-or-later
; Copyright (C) 2026 JimmeYoumu
#Include SettingsAppearance.ahk
#Include SettingsViewport.ahk

global WTSettingsLayout := {frameTop: 36, frameBottomMargin: 9, footerPadding: 6, footerButtonHeight: 24,
    pageHeights: [304, 268, 416, 292, 248]}

ShowSettings(*) {
    OpenSettings(1)
}

ShowStartup(*) {
    OpenSettings(1)
}

EnsureSettingsWindow() {
    global WT
    if !WT.settings {
        g := Gui(, "WindowTool")
        g.SetFont("s9", "Microsoft YaHei UI")
        WT.settingsPane := g.AddText("x9 y" WTSettingsLayout.frameTop " w510 h370 +0x04000000", "")
        tabs := g.AddTab3("x9 y9 w510 h28 +0x04000000", ["窗口", "常规", "快捷键", "状态与诊断", "关于"])
        tabs.UseTab()
        InitSettingsAppearance(tabs, WT.settingsPane)
        g.BackColor := Format("{:06X}", SettingsSurfaceColor())
        WT.pageControls := []
        seen := Map(WT.settingsPane.Hwnd, true, tabs.Hwnd, true)
        CreateManagerPage(g)
        WT.pageControls.Push(SettingsPageControls(g, seen))
        CreateGeneralPage(g)
        WT.pageControls.Push(SettingsPageControls(g, seen))
        CreateHotkeyPage(g)
        WT.pageControls.Push(SettingsPageControls(g, seen))
        CreateDiagnosticsPage(g)
        WT.pageControls.Push(SettingsPageControls(g, seen))
        CreateAboutPage(g)
        WT.pageControls.Push(SettingsPageControls(g, seen))
        WT.keyStatus := g.AddText("x20 y254 w407 h24 +0x4300", "")
        WT.resetButton := g.AddButton("x12 y460 w128 h26", "恢复本页默认")
        WT.resetButton.OnEvent("Click", ResetSettingsPage)
        WT.okButton := g.AddButton("x288 y460 w70 h26 Default", "确定")
        WT.okButton.OnEvent("Click", (*) => ApplySettings(true))
        cancel := g.AddButton("x368 y460 w70 h26", "取消")
        cancel.OnEvent("Click", (*) => CloseSettings("Discard"))
        apply := g.AddButton("x448 y460 w70 h26", "应用")
        apply.OnEvent("Click", (*) => ApplySettings())
        WT.configButtons := [WT.resetButton, WT.okButton, cancel, apply]
        WT.closeButton := g.AddButton("x448 y460 w70 h26 Hidden", "关闭")
        WT.closeButton.OnEvent("Click", (*) => CloseSettings())
        tabs.OnEvent("Change", SettingsTabChanged)
        g.OnEvent("Close", (*) => (CloseSettings(), true))
        g.OnEvent("Escape", (*) => (CloseSettings(), true))
        WT.settings := g, WT.tabs := tabs
        DllCall("SetWindowPos", "Ptr", WT.settingsPane.Hwnd, "Ptr", 1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
        OnMessage(0x0232, SettingsSizingDone)
        OnMessage(0x114, SettingsScroll)
        OnMessage(0x115, SettingsScroll)
        OnMessage(0x20A, SettingsWheel)
        OnMessage(0x200, SettingsMouseMove)
        WT.pageMessages := Map(), WT.statusPage := 0
    }
}

OpenSettings(page := 1, checkStartup := true) {
    global WT
    EnsureSettingsWindow()
    ; 托盘和第二实例直接设置标签值，不会触发 Change 事件。
    if page != 2
        CancelRecording()
    ; 已打开时保留尚未应用的编辑。
    ResetSettingsViewport()
    if !DllCall("IsWindowVisible", "Ptr", WT.settings.Hwnd) {
        CancelRecording()
        FillSettings(WT.configuredKeys.Length ? WT.configuredKeys : WT.keys)
        WT.winF11Option.Value := WT.winF11Hook
        WT.processOption.Value := WT.showProcess
        WT.timeOption.Value := WT.showTime
        WT.startupEnable.Value := WT.startupBaseline
        WT.resetWidths := false
        WT.pageMessages := Map(), WT.statusPage := 0
        WT.keyStatus.Text := ""
    }
    WT.tabs.Value := page + 1
    UpdateSettingsFooter(checkStartup)
    if WT.tabs.Value = 4
        RefreshDiagnostics()
    ShowSettingsLayout()
}

CreateGeneralPage(g) {
    global WT
    AddSettingsGroup(g, "x17 y46 w494 h68", "登录启动")
    WT.startupInfo := g.AddButton("x205 y61 w23 h21", "ⓘ")
    WT.startupInfo.OnEvent("Click", (*) => MsgBox(StartupHelpText(), "WindowTool", "Owner" WT.settings.Hwnd))
    SubclassSettingsControl(WT.startupInfo, 9)
    WT.startupEnable := g.AddCheckbox("x29 y61 w176 h21 Disabled", "登录时以管理员身份启动")
    WT.startupStatus := g.AddText("x239 y61 w169 h21 +0x200", "")
    g.AddButton("x417 y60 w83 h24", "重新检测").OnEvent("Click", (*) => RefreshStartup())
    WT.startupRepair := g.AddButton("x417 y86 w83 h23 Hidden", "立即修复")
    WT.startupRepair.OnEvent("Click", (*) => (ChangeStartup(true), SettingsOptionChanged()))
    WT.startupNote := g.AddText("x29 y86 w382 h22 +0x200", "")
    AddSettingsGroup(g, "x17 y121 w494 h45", "窗口列表")
    WT.processOption := g.AddCheckbox("x29 y136 w178 h22", "显示所属程序")
    WT.timeOption := g.AddCheckbox("x215 y136 w178 h22", "显示收起时间")
    AddSettingsGroup(g, "x17 y174 w494 h47", "配置文件")
    SplitPath(WT.ini, &filename)
    g.AddEdit("x29 y189 w279 h24 ReadOnly -Multi", filename)
    g.AddButton("x318 y189 w86 h24", "打开文件").OnEvent("Click", (*) => OpenLocalFile(WT.ini))
    g.AddButton("x414 y189 w86 h24", "打开目录").OnEvent("Click", (*) => Run('explorer.exe "' A_ScriptDir '"'))
    for control in [WT.startupEnable, WT.processOption, WT.timeOption]
        control.OnEvent("Click", SettingsOptionChanged)
}

CreateHotkeyPage(g) {
    global WT
    WT.controls := []
    WT.controls.Length := Actions().Length
    WT.keyHints := Map()
    WT.keyHeaders := [g.AddText("x20 y40 w150 h18 +0x200", "操作"),
        g.AddText("x177 y40 w215 h18 Center +0x200", "快捷键 · 点击录制"),
        g.AddText("x407 y40 w100 h18 +0x200", "状态")]
    for header in WT.keyHeaders
        SetSettingsTextColor(header, WTColors.muted)
    y := 59
    ; 显示按 F10 / F11 / F12 排列，索引仍对应原配置。
    for row, i in [1, 2, 3, 6, 5, 4, 7, 8, 9, 10] {
        if row = 1 || row = 4 || row = 7 {
            g.SetFont("w600")
            title := row = 1 ? "收起、恢复与管理" : row = 4 ? "窗口定位" : "其他操作"
            heading := g.AddText("x20 y" y " w488 h18", title)
            g.SetFont("w400")
            SubclassSettingsControl(heading, 6)
            y += 18
        }
        enabled := g.AddCheckbox("x20 y" y " w150 h21", Actions()[i].label)
        display := g.AddButton("x177 y" y " w215 h21", "未设置")
        state := g.AddText("x407 y" y " w100 h21 +0x300", "")
        help := g.AddButton("x407 y" y " w76 h21 Hidden", "被占用 ›")
        help.OnEvent("Click", ShowXboxShortcutHelp)
        SubclassSettingsControl(help, 9)
        c := {enabled: enabled, display: display, state: state, help: help, key: ""}
        WT.controls[i] := c
        WT.keyHints[display.Hwnd] := c, WT.keyHints[state.Hwnd] := c
        SubclassSettingsControl(display, 4, i)
        SubclassSettingsControl(state, 5, i)
        enabled.OnEvent("Click", SettingsOptionChanged)
        display.OnEvent("Click", ActivateKeyField.Bind(c))
        y += 23
        if row = 3 || row = 6
            y += 2
    }
    WT.winF11Option := g.AddCheckbox("x20 y349 w135 h21", "Win+F11 兼容模式")
    WT.winF11Option.OnEvent("Click", SettingsOptionChanged)
    WT.compatInfo := g.AddButton("x157 y349 w23 h21", "ⓘ")
    WT.compatInfo.OnEvent("Click", ShowXboxShortcutHelp)
    SubclassSettingsControl(WT.compatInfo, 9)
    WT.xboxSettings := g.AddButton("x404 y348 w106 h23 Hidden", "Xbox 设置…")
    WT.xboxSettings.OnEvent("Click", ShowXboxShortcutHelp)
}

CreateDiagnosticsPage(g) {
    global WT
    ; 视图控件由页面统一切换。二级导航无需 Tab3 的内部页面窗口占用绘制区域。
    WT.diagnosticTabs := g.AddTab2("x20 y46 w488 h27", ["概况", "详细信息"])
    WT.diagnosticTabs.UseTab()
    SubclassSettingsControl(WT.diagnosticTabs, 7)
    SetSettingsTabPadding(WT.diagnosticTabs.Hwnd)
    WT.diagnosticTabs.OnEvent("Change", ShowDiagnosticView)
    WT.diagnosticOverview := Map(), WT.diagnosticValues := [], WT.diagnosticIcons := []
    for index, label in ["运行权限", "快捷键", "托盘图标", "登录启动", "窗口恢复"] {
        y := 78 + (index - 1) * 27
        title := g.AddText("x20 y" y " w90 h22 +0x200", label)
        icon := g.AddText("x108 y" y " w22 h22 Center +0x200", "")
        WT.diagnosticIcons.Push(icon)
        SubclassSettingsControl(icon, 10)
        WT.diagnosticOverview[icon.Hwnd] := icon
        value := g.AddText("x134 y" y " w199 h22 +0x4300", "")
        WT.diagnosticOverview[title.Hwnd] := title, WT.diagnosticOverview[value.Hwnd] := value
        WT.diagnosticValues.Push(value)
    }
    WT.locateConflict := g.AddButton("x340 y105 w77 h23", "定位冲突")
    WT.locateConflict.OnEvent("Click", LocateShortcutConflict)
    retry := g.AddButton("x425 y105 w85 h23", "重新检测")
    retry.OnEvent("Click", RetryConfiguredKeys)
    repair := g.AddButton("x425 y132 w85 h23", "修复托盘")
    repair.OnEvent("Click", RepairTrayFromSettings)
    startup := g.AddButton("x425 y159 w85 h23", "前往常规")
    startup.OnEvent("Click", ShowStartup)
    for button in [WT.locateConflict, retry, repair, startup]
        WT.diagnosticOverview[button.Hwnd] := button
    WT.diagnostics := g.AddEdit("x20 y78 w490 h141 ReadOnly -Wrap HScroll VScroll", "")
    RefreshDiagnosticColors()
    g.AddButton("x20 y224 w76 h23", "刷新状态").OnEvent("Click", RefreshDiagnosticsPage)
    g.AddButton("x104 y224 w76 h23", "打开日志").OnEvent("Click", (*) => OpenLocalFile(WT.log))
    g.AddButton("x396 y224 w114 h23", "复制脱敏信息").OnEvent("Click", CopySafeDiagnostics)
    g.AddButton("x188 y224 w102 h23", "打开配置目录").OnEvent("Click", (*) => Run('explorer.exe "' A_ScriptDir '"'))
}

CreateAboutPage(g) {
    global WT
    if FileExist(AppIconPath())
        WT.aboutIcon := g.AddPicture("x29 y53 w60 h60 Icon1", AppIconPath())
    g.SetFont("s11 w600")
    g.AddText("x100 y43 w400 h23 +0x200", "WindowTool")
    g.SetFont("s9 w400")
    WT.versionLabel := g.AddText("x100 y66 w400 h17 +0x200", WT.version)
    g.AddText("x100 y83 w400 h17 +0x200", "GPL-2.0-or-later  ·  © 2026 JimmeYoumu")
    g.AddLink("x100 y101 w400 h22", '<a href="https://github.com/Jimme/WindowTool">项目主页</a>　'
        . '<a href="https://github.com/Jimme/WindowTool/blob/main/CHANGELOG.md">更新记录</a>　'
        . '<a href="https://github.com/Jimme/WindowTool/issues">反馈问题</a>　<a id="license">查看许可证</a>')
        .OnEvent("Click", AboutLink)
    AddSettingsGroup(g, "x17 y126 w494 h78", "版本更新")
    WT.updateButton := g.AddButton("x29 y147 w95 h21", "检查更新")
    WT.updateButton.OnEvent("Click", CheckForUpdates)
    WT.releaseButton := g.AddButton("x132 y147 w95 h21", "打开发布页")
    WT.releaseButton.OnEvent("Click", (*) => Run("https://github.com/Jimme/WindowTool/releases"))
    WT.updateStatus := g.AddText("x29 y171 w469 h32 +0x100", "手动检查 GitHub 正式版，不自动下载或安装。")
}

AboutLink(control, idOrUrl, *) {
    if idOrUrl = "license"
        ShowLicense()
    else if InStr(idOrUrl, "https://github.com/Jimme/WindowTool") = 1
        Run(idOrUrl)
}

ClearConfigMessages() {
    global WT
    WT.pageMessages[2] := "", WT.pageMessages[3] := ""
    if WT.statusPage = 2 || WT.statusPage = 3
        WT.keyStatus.Text := ""
}

SettingsOptionChanged(control := 0, *) {
    global WT
    if control = WT.startupEnable
        WT.startupRetry := -1
    ClearConfigMessages()
    WT.keyStatus.Text := HasUnsavedSettings() ? "有未应用的修改" : ""
    RefreshKeyStates()
}

SettingsPageControls(g, seen) {
    controls := []
    for hwnd, ctrl in g {
        if !seen.Has(hwnd) {
            seen[hwnd] := true
            controls.Push(ctrl)
        }
    }
    return controls
}

HideInactiveSettingsPages() {
    global WT
    for page, controls in WT.pageControls {
        if page != WT.tabs.Value
            for ctrl in controls
                ctrl.Visible := false
    }
}

ShowSettingsPageControls() {
    global WT
    for ctrl in WT.pageControls[WT.tabs.Value] {
        if ctrl = WT.xboxSettings || ctrl = WT.managerEmptyTitle || ctrl = WT.managerEmptyDetail
            || ctrl = WT.diagnostics || WT.diagnosticOverview.Has(ctrl.Hwnd)
            continue
        ctrl.Visible := true
    }
    if WT.tabs.Value = 4
        ShowDiagnosticView()
    WT.startupRepair.Visible := WT.tabs.Value = 2 && WT.startupRepair.Enabled
    RefreshKeyStates()
    UpdateManagerEmpty()
}

ShowSettingsLayout(activate := true) {
    global WT
    position := ""
    if HasProp(WT, "settingsPlaced") {
        ; WinGetPos/WinMove 使用同一个屏幕坐标空间，避免把 GUI 尺寸的 DPI 换算叠加到坐标。
        WT.settings.GetPos(&x, &y)
        position := " x" x " y" y
    }
    height := WTSettingsLayout.pageHeights[WT.tabs.Value]
    WT.settings.Show("w528 h" height position (activate ? "" : " NA"))
    WT.settingsPlaced := true
    ; 先按目标页面定尺寸，再显示该页控件，防止原生控件在旧布局中重绘。
    ShowSettingsPageControls()
    ; 列表不可见时 Windows 可能延后更新滚动条，显示后再按实际客户区校正。
    if WT.tabs.Value = 1
        FitManagerColumns()
    FitSettingsToWorkArea()
    ; 尺寸和可见性全部就绪后，重画父窗口与子控件，清除旧尺寸留下的像素。
    DllCall("RedrawWindow", "Ptr", WT.settings.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x185)
}

UpdateSettingsFooter(checkStartup := true) {
    global WT
    if WT.statusPage = 1
        SaveManagerWidths()
    if checkStartup
        EnsureStartupStatus()
    if WT.statusPage {
        previous := WT.keyStatus.Text
        transient := previous = "有未应用的修改" || InStr(previous, "已保存") = 1
        WT.pageMessages[WT.statusPage] := transient ? "" : previous
    }
    WT.statusPage := WT.tabs.Value
    config := WT.tabs.Value = 2 || WT.tabs.Value = 3
    message := WT.pageMessages.Get(WT.statusPage, "")
    WT.keyStatus.Text := message != "" ? message : WT.statusPage = 4 ? "诊断操作立即生效，不修改尚未应用的设置。"
        : config && HasUnsavedSettings() ? "有未应用的修改" : ""
    HideInactiveSettingsPages()
    for button in WT.configButtons
        button.Visible := config
    WT.keyStatus.Visible := config || WT.tabs.Value = 4
    WT.resetButton.Enabled := config
    WT.closeButton.Visible := !config
    PositionSettingsFooter(WT.tabs.Value, config)
    WT.okButton.Opt(config ? "+Default" : "-Default")
    WT.closeButton.Opt(config ? "-Default" : "+Default")
    ToolTip()
    UpdateSettingsHover(0)
    WT.hintRunning := true
    SetTimer(SettingsHint, 60)
    if WT.tabs.Value = 1
        RefreshManager()
}

SettingsFrameBottom(page) => WTSettingsLayout.pageHeights[page] - WTSettingsLayout.frameBottomMargin

SettingsFooterTop(page) => SettingsFrameBottom(page) - WTSettingsLayout.footerButtonHeight - 2 * WTSettingsLayout.footerPadding

PositionSettingsFooter(page, config) {
    global WT
    y := SettingsFooterTop(page) + WTSettingsLayout.footerPadding
    height := WTSettingsLayout.footerButtonHeight
    if config {
        WT.keyStatus.Move(132, y, 148, height)
        for index, x in [18, 294, 369, 444]
            WT.configButtons[index].Move(x, y, index = 1 ? 102 : 66, height)
    } else {
        WT.keyStatus.Move(20, y, 407, height)
        WT.closeButton.Move(442, y, page = 1 ? 69 : 68, height)
        if page = 1
            for control in [WT.restoreSelectedButton, WT.restoreAllButton, WT.summary]
                control.Move(, y, , height)
    }
}

SettingsTabChanged(*) {
    global WT
    ResetSettingsViewport()
    CancelRecording()
    UpdateSettingsFooter()
    if WT.tabs.Value = 4
        RefreshDiagnostics()
    ShowSettingsLayout(false)
}

RefreshKeyStates() {
    global WT
    if !WT.settings
        return
    hotkeyPage := WT.tabs.Value = 3
    WT.configButtons[4].Enabled := HasUnsavedSettings()
    xboxConflict := false
    for i, c in WT.controls {
        desired := c.enabled.Value ? c.key : ""
        saved := WT.configuredKeys.Length >= i ? WT.configuredKeys[i] : ""
        recording := WT.recorder && WT.recorder.control = c
        state := recording ? "录制中" : c.enabled.Value && c.key = "" ? "待录制"
            : desired != saved ? (desired = "" ? "待停用" : saved = "" ? "待启用" : "待修改")
            : WT.keyErrors.Has(i) ? "冲突（已保留）" : WT.keys.Length >= i && WT.keys[i] != "" ? "运行中" : "未启用"
        label := recording ? "录制中… 点击取消" : c.key = "" ? "未设置" : KeyLabel(c.key)
        if c.display.Text != label
            c.display.Text := label
        if c.state.Text != state {
            c.state.Text := state
            InvalidateSettingsControl(c.display.Hwnd)
            InvalidateSettingsControl(c.state.Hwnd)
        }
        isWinF11 := false
        if hotkeyPage && desired != "" {
            ; 比较组合签名，也识别旧配置中使用 vk7A 的同一键位。
            try isWinF11 := ParseKey(desired).signature = "8:122"
        }
        xboxConflict := xboxConflict || isWinF11
        occupied := isWinF11 && state = "冲突（已保留）" && InStr(WT.keyErrors[i], "Windows 错误 1409")
        c.help.Visible := !!occupied
        c.state.Visible := hotkeyPage && !occupied
    }
    WT.winF11Option.Visible := hotkeyPage
    WT.xboxSettings.Visible := xboxConflict
}

ShowXboxShortcutHelp(*) {
    global WT
    CancelRecording()
    answer := MsgBox(
        "Win+F11 可能被 Xbox 模式或其他程序占用。若设备启用了 Xbox 模式，可在 Windows 设置 → 游戏 → Xbox 模式关闭该功能。"
        . "`n`n普通电脑关闭「启用 Xbox 模式」。`n游戏掌机将主页应用设为「无」。"
        . "`n`n关闭 Xbox 模式后若 Win+F11 仍被占用，可勾选「Win+F11 兼容模式」并应用。兼容模式可能优先于其他使用该键的软件。"
        . "`n`n现在打开 Windows 的 Xbox 模式设置？", "WindowTool", "OKCancel Iconi Owner" WT.settings.Hwnd)
    if answer != "OK"
        return
    try Run("ms-settings:gaming-fullscreen")
    catch Error
        WT.keyStatus.Text := "无法打开 Xbox 模式设置。请在 Windows 设置 → 游戏中查找「Xbox 模式」。"
}

ApplySettings(closeAfter := false) {
    global WT
    CancelRecording()
    ClearConfigMessages()
    wantedStartup := WT.startupEnable.Value
    if !SaveSettings(WT.controls, WT.keyStatus, {process: WT.processOption.Value, time: WT.timeOption.Value},
        !!WT.winF11Option.Value) {
        return ShowSaveFailure(WT.failedKey ? 2 : WT.tabs.Value - 1, WT.keyStatus.Text, WT.failedKey)
    }
    if StartupChoicePending() {
        if !WT.startupEnable.Enabled || WT.startupChecked < 0
            return ShowSaveFailure(1, "自启未应用，请重新检测。快捷键与列表已保存。")
        if !ChangeStartup(wantedStartup) {
            WT.startupRetry := StartupConfirmed(wantedStartup) ? -1 : wantedStartup
            return ShowSaveFailure(1, "自启未确认，请重新检测。快捷键与列表已保存。")
        }
    }
    RefreshKeyStates()
    RefreshDiagnostics()
    if closeAfter
        CloseSettings("Discard")
    return true
}

ShowSaveFailure(page, message, keyIndex := 0) {
    global WT
    if page != 1 && page != 2
        page := 1
    ; 先清掉来源页的中间提示，避免切页时把错误缓存到错误的页面。
    if WT.tabs.Value != page + 1 && DllCall("IsWindowVisible", "Ptr", WT.settings.Hwnd) {
        WT.keyStatus.Text := ""
        OpenSettings(page, false)
    }
    WT.keyStatus.Text := message
    WT.pageMessages[page + 1] := message
    RefreshKeyStates()
    if keyIndex && DllCall("IsWindowVisible", "Ptr", WT.settings.Hwnd)
        WT.controls[keyIndex].display.Focus()
    return false
}

HasUnsavedSettings() {
    global WT
    if !WT.settings
        return false
    for i, c in WT.controls {
        saved := WT.configuredKeys.Length >= i ? WT.configuredKeys[i] : WT.keys[i]
        if !!c.enabled.Value != (saved != "") || (c.enabled.Value && c.key != saved)
            return true
    }
    return WT.resetWidths || WT.processOption.Value != WT.showProcess || WT.timeOption.Value != WT.showTime
        || !!WT.winF11Option.Value != WT.winF11Hook
        || StartupChoicePending()
}

ShowLicense(*) {
    global WT
    if !HasProp(WT, "licenseGui") || !WT.licenseGui {
        license := ReadLicense()
        g := Gui("+Owner" WT.settings.Hwnd, "WindowTool")
        g.SetFont("s9", "Microsoft YaHei UI")
        WT.licenseText := g.AddEdit("w520 r24 ReadOnly", license)
        g.AddButton("xm w80", "关闭").OnEvent("Click", (*) => g.Hide())
        g.OnEvent("Close", (*) => g.Hide())
        g.OnEvent("Escape", (*) => g.Hide())
        WT.licenseGui := g
    }
    WT.licenseGui.Show()
    SendMessage(0xB1, 0, 0, WT.licenseText.Hwnd) ; EM_SETSEL
    SendMessage(0xB7, 0, 0, WT.licenseText.Hwnd) ; EM_SCROLLCARET
}

ReadLicense() {
    if !A_IsCompiled
        return FileRead(A_ScriptDir "\LICENSE", "UTF-8")
    ; 编译版内嵌许可，源码版按脚本绝对路径读取。
    path := A_Temp "\WindowTool-license-" DllCall("GetCurrentProcessId") ".txt"
    try {
        FileInstall("LICENSE", path, true)
        return FileRead(path, "UTF-8")
    } finally {
        if FileExist(path)
            FileDelete(path)
    }
}

ResetSettingsPage(*) {
    global WT
    CancelRecording()
    ClearConfigMessages()
    if WT.tabs.Value = 3 {
        FillSettings(DefaultKeys())
        WT.winF11Option.Value := false
    } else if WT.tabs.Value = 2 {
        WT.resetWidths := WT.manualWidths != ""
        if WT.startupEnable.Enabled {
            WT.startupRetry := -1
            WT.startupEnable.Value := false
        }
        WT.processOption.Value := true, WT.timeOption.Value := true
    } else
        return
    RefreshKeyStates()
    WT.keyStatus.Text := !WT.configButtons[4].Enabled ? "已是默认值，无需应用。"
        : WT.tabs.Value = 2 && WT.startupEnable.Enabled && WT.startupBaseline
            ? "应用后将关闭登录启动。" : "已重置，请应用修改。"
}

RetryConfiguredKeys(*) {
    global WT
    CancelRecording()
    ; 保留全部有效绑定，仅重试当前失败项，避免释放其他程序可以抢占的键位。
    for index in WT.keyErrors.Clone() {
        candidate := WT.keys.Clone()
        candidate[index] := WT.configuredKeys[index]
        try {
            RegisterKeys(candidate)
            WT.keyErrors.Delete(index)
        } catch Error as e
            WT.keyErrors[index] := e.Message
    }
    RefreshKeyStates()
    RefreshDiagnostics()
    UpdateSummary()
    WT.keyStatus.Text := WT.keyErrors.Count ? "仍有 " WT.keyErrors.Count " 项不可用，详见状态与诊断。" : "已重新检测，已配置快捷键均可用。"
}

ShowDiagnosticView(*) {
    global WT
    overview := WT.diagnosticTabs.Value = 1
    for , control in WT.diagnosticOverview
        control.Visible := overview
    WT.diagnostics.Visible := !overview
    InvalidateSettingsControl(WT.diagnosticTabs.Hwnd)
}

LocateShortcutConflict(*) {
    global WT
    for index in WT.keyErrors {
        OpenSettings(2)
        WT.controls[index].display.Focus()
        break
    }
}

RefreshDiagnosticsPage(*) {
    global WT
    RefreshStartup()
    RefreshDiagnostics()
    WT.keyStatus.Text := "已刷新运行状态。"
}

RefreshDiagnostics() {
    global WT
    if !WT.settings
        return
    text := "版本：" WT.version "`r`n运行权限：" (A_IsAdmin ? "管理员" : "普通用户")
        . "`r`n程序路径：" A_ScriptFullPath "`r`n配置文件：" WT.ini
        . "`r`n日志文件：" WT.log "`r`n恢复记录：" (WT.recoveryBlocked ? "异常，已禁止继续收起" : "正常")
        . "`r`n已收起窗口：" WT.windows.Count "；等待恢复：" WT.pendingRestore.Count "；确认收起：" WT.pendingHide.Count
        . "`r`n`r`n自启（点击常规页重新检测可更新）：`r`n" (HasProp(WT, "startupDetails") ? WT.startupDetails : WT.startupStatus.Text)
    for i, errorText in WT.keyErrors
        text .= "`r`n`r`n" Actions()[i].label "：" errorText
    if WT.bindings.Has("8:122")
        text .= "`r`n`r`nWin+F11：" (WT.bindings["8:122"].hook != "" ? "已绑定（键盘钩子）" : "已绑定（系统注册）")
    else if WT.winF11Hook
        text .= "`r`n`r`nWin+F11：兼容模式已开启，当前无生效绑定。"
    for scope, errorText in WT.activeIssues
        text .= "`r`n`r`n当前问题：" errorText
    if WT.lastError != ""
        text .= "`r`n`r`n最近一次错误（历史记录）：" WT.lastError
    if WT.warnings != ""
        text .= "`r`n`r`n" WT.warnings
    ; Edit.Value 读取时会转换换行符，Text 保留原始 CRLF。
    if !(WT.diagnostics.Text == text)
        WT.diagnostics.Value := text
    if WT.tabs.Value != 4
        return
    conflicts := WT.keyErrors.Count
    firstKey := ""
    for index in WT.keyErrors {
        if index <= WT.configuredKeys.Length
            firstKey := StrReplace(KeyLabel(WT.configuredKeys[index]), " + ", "+")
        break
    }
    tray := TrayExists()
    WT.locateConflict.Enabled := conflicts > 0
    labels := [A_IsAdmin ? "管理员" : "普通用户",
        conflicts ? conflicts " 项不可用" (firstKey != "" ? " · " firstKey : "")
            : WT.bindings.Count ? WT.bindings.Count " 项已生效" : "未启用",
        tray ? "可用" : "未检测到", WT.startupLabel,
        WT.recoveryBlocked ? "恢复记录异常，已禁止继续收起"
            : WT.windows.Count " 个已收起，" WT.pendingRestore.Count " 个正在恢复"
                . (WT.pendingHide.Count ? "，" WT.pendingHide.Count " 个收起中" : "")]
    shades := [WTColors.ink, conflicts ? WTColors.conflict : WTColors.ink,
        tray ? WTColors.ink : WTColors.warning, WT.startupWarning ? WTColors.warning : WTColors.ink,
        WT.recoveryBlocked ? WTColors.conflict : WTColors.ink]
    for index, control in WT.diagnosticValues {
        neutral := index = 1 || index = 5 || (index = 2 && !WT.bindings.Count) || (index = 4 && !WT.startupWarning && !WT.startupBaseline)
        problem := shades[index] != WTColors.ink
        WT.diagnosticIcons[index].Text := problem ? "⚠" : neutral ? "ⓘ" : "✓"
        SetSettingsTextColor(WT.diagnosticIcons[index], problem ? shades[index] : neutral ? WTColors.accent : WTColors.ok)
        control.Text := labels[index]
        SetSettingsTextColor(control, shades[index])
    }
}

SafeDiagnostics() {
    global WT
    ; 白名单生成，禁止拼接本地诊断文本、异常、路径、窗口标题和自定义键位。
    return "WindowTool " WT.version "`r`n权限 " (A_IsAdmin ? "管理员" : "普通用户")
        . "`r`n快捷键生效 " WT.bindings.Count "，异常 " WT.keyErrors.Count
        . "`r`nWin+F11 兼容模式 " (WT.winF11Hook ? "开" : "关")
        . "`r`n托盘 " (TrayExists() ? "可用" : "未检测到")
        . "`r`n登录启动 " (WT.startupWarning ? "需检查" : WT.startupBaseline ? "启用" : "关闭")
        . "`r`n恢复记录 " (WT.recoveryBlocked ? "异常" : "正常")
        . "，收起 " WT.windows.Count "，待恢复 " WT.pendingRestore.Count
}

CopySafeDiagnostics(*) {
    global WT
    try {
        A_Clipboard := SafeDiagnostics()
        WT.keyStatus.Text := "已复制脱敏信息，不含路径、窗口标题、键位和日志。"
    } catch
        WT.keyStatus.Text := "无法复制，请稍后重试。"
}

RepairTrayFromSettings(*) {
    global WT
    StartTrayRecovery()
    RefreshDiagnostics()
    WT.keyStatus.Text := TrayExists() ? "托盘图标已存在。Windows 可能将其放在折叠区。" : "托盘尚未恢复，正在重试。"
}

OpenLocalFile(path) {
    if !FileExist(path) {
        MsgBox("文件尚未生成或不存在：`n" path, "WindowTool")
        return
    }
    Run('notepad.exe "' path '"')
}
