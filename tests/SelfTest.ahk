; SPDX-License-Identifier: GPL-2.0-or-later
; Copyright (C) 2026 JimmeYoumu
; 仅操作专用测试窗口、测试文件及测试命名空间。
RunSelfTests() {
    global WT
    if A_Args.Length = 2 && A_Args[2] = "--background"
        RunBackgroundTests()
    WT.ini := A_ScriptDir "\tests\test.ini"
    WT.journal := A_ScriptDir "\tests\test.hidden"
    WT.log := A_ScriptDir "\tests\test.log"
    WT.prop := "Kirara.WindowTool.Hidden.Test.v1"
    output := A_ScriptDir "\tests\results.txt"
    FileOpen(output, "w", "UTF-8").Close()
    results := [], fixtures := [], blocker := 0
    try {
        DetectHiddenWindows(true)
        WT.keys := TestKeys()
        p := ParseKey("#^!F10")
        Assert(p.modifiers = 11 && p.vk = 0x79, "解析组合键", results)
        Assert(ParseKey("^+Tab").vk = 9 && ParseKey("^!CapsLock").vk = 20,
            "Tab 与 CapsLock 可解析", results)
        Assert(Actions().Length = 10, "十项功能共用配置定义", results)
        defaults := DefaultKeys()
        Assert(defaults[1] = "^+CapsLock" && defaults[2] = "^!CapsLock"
            && defaults[3] = "#F9", "新默认快捷键", results)
        Assert(defaults[4] = "#F12" && defaults[5] = "#F11" && defaults[6] = "#F10",
            "原定位默认保持一致", results)
        Assert(Throws(() => ParseKey("F1")) && Throws(() => ParseKey("^Ctrl")),
            "拒绝裸键及单独修饰键", results)
        RegisterKeys(WT.keys)
        WT.nextKeyId := 0xBFFF
        recycled := NextKeyId([{id:0x2000}])
        Assert(recycled = 0x200B, "循环分配跳过已有及暂存编号", results)
        duplicate := WT.keys.Clone(), duplicate[2] := "+!^F1"
        Assert(Throws(() => RegisterKeys(duplicate)) && WT.bindings.Count = 10,
            "重复组合验证不影响原注册", results)
        blocker := Gui()
        Assert(DllCall("RegisterHotKey", "Ptr", blocker.Hwnd, "Int", 900,
            "UInt", 7, "UInt", 0x7A), "准备外部快捷键冲突", results)
        conflict := WT.keys.Clone(), conflict[2] := "^!+F11"
        Assert(Throws(() => RegisterKeys(conflict)) && WT.bindings.Count = 10,
            "外部冲突不注销旧快捷键", results)
        Assert(!DllCall("RegisterHotKey", "Ptr", blocker.Hwnd, "Int", 901,
            "UInt", 7, "UInt", 0x70), "失败后旧组合仍被真实占用", results)
        DllCall("UnregisterHotKey", "Ptr", blocker.Hwnd, "Int", 900)
        swap := WT.keys.Clone(), swap[1] := WT.keys[2], swap[2] := WT.keys[1]
        RegisterKeys(swap)
        Assert(WT.keys[1] = "^!+F2" && WT.bindings.Count = 10, "可原子交换两个功能的组合", results)
        RegisterKeys(TestKeys())
        disabled := WT.keys.Clone(), disabled[10] := ""
        RegisterKeys(disabled)
        Assert(WT.bindings.Count = 9, "单独禁用功能", results)
        hookKeys := TestKeys(), hookKeys[1] := "^!+CapsLock", hookKeys[4] := "^!+F12"
        RegisterKeys(hookKeys)
        Assert(WT.bindings[ParseKey(hookKeys[1]).signature].hook != ""
            && WT.bindings[ParseKey(hookKeys[4]).signature].hook != "", "CapsLock 与 F12 使用键盘钩子", results)
        UnregisterKeys()
        WT.keys := TestKeys()
        Assert(NextRatio(2, 0, 1000, [0, 0.5, 1]) = 0.5
            && NextRatio(500, 0, 1000, [0, 0.5, 1]) = 1
            && NextRatio(1000, 0, 1000, [0, 0.5, 1]) = 0, "定位循环三档", results)
        Loop 4 {
            runtime := A_IsCompiled ? EnvGet("WINDOWTOOL_AHK") : A_AhkPath
            if runtime = ""
                runtime := A_ProgramFiles "\AutoHotkey\v2\AutoHotkey64.exe"
            Run('"' runtime '" "' A_ScriptDir '\tests\Fixture.ahk"' (A_Index = 3 ? " --legacy" : A_Index = 4 ? " --per-monitor" : ""), , , &pid)
            hwnd := WinWait("WindowTool Test Fixture " pid, , 10)
            fixtures.Push({pid: pid, hwnd: hwnd})
        }
        hwnd := fixtures[1].hwnd
        target := "ahk_id " hwnd
        WinGetPos(&x, &y, &w, &h, target)
        PositionWindow(hwnd, "center")
        WinGetPos(&cx, &cy, &cw, &ch, target)
        Assert(cw = w && ch = h, "定位不改变窗口大小", results)
        PositionWindow(hwnd, "center")
        WinGetPos(&cx2, &cy2, , , target)
        Assert(cx2 = cx && cy2 = cy, "重复居中保持位置", results)
        px := -3, py := 503
        ConstrainLegacyOrigin("horizontal", &px, &py, 0, 0)
        Assert(px = 0 && py = 503, "旧式窗口边界约束不改纵坐标", results)
        px := -1923, py := -5
        ConstrainLegacyOrigin("vertical", &px, &py, -1920, 0)
        Assert(px = -1923 && py = 0, "垂直边界约束不改横坐标", results)
        ConstrainLegacyOrigin("center", &px, &py, -1920, 0)
        Assert(px = -1920 && py = 0, "负坐标屏幕约束使用实际原点", results)
        Assert(DllCall("GetAwarenessFromDpiAwarenessContext", "Ptr", DllCall("GetWindowDpiAwarenessContext", "Ptr", fixtures[3].hwnd, "Ptr"), "Int") = 0,
            "兼容性窗口实际为 DPI 不感知模式", results)
        Assert(DllCall("GetAwarenessFromDpiAwarenessContext", "Ptr", DllCall("GetWindowDpiAwarenessContext", "Ptr", fixtures[4].hwnd, "Ptr"), "Int") = 2,
            "现代窗口实际为逐显示器 DPI 模式", results)
        for fixtureIndex in [1, 3, 4] {
            testHwnd := fixtures[fixtureIndex].hwnd
            Loop MonitorGetCount() {
                monitorIndex := A_Index
                PlaceFixtureOnMonitor(testHwnd, monitorIndex)
                PositionWindow(testHwnd, "center")
                Sleep(80)
                baseline := PhysicalGeometry(testHwnd)
                xs := Map(), ys := Map(), stable := true
                Loop 12 {
                    PositionWindow(testHwnd, "horizontal")
                    Sleep(80)
                    actual := PhysicalGeometry(testHwnd)
                    stable := stable && actual.y = baseline.y && actual.w = baseline.w && actual.h = baseline.h
                    xs[actual.x] := true
                }
                Assert(stable && xs.Count = 3, "连续水平循环保持纵坐标和尺寸 " fixtureIndex "/" monitorIndex, results)
                baseline := PhysicalGeometry(testHwnd)
                Loop 12 {
                    PositionWindow(testHwnd, "vertical")
                    Sleep(80)
                    actual := PhysicalGeometry(testHwnd)
                    stable := stable && actual.x = baseline.x && actual.w = baseline.w && actual.h = baseline.h
                    ys[actual.y] := true
                }
                Assert(stable && ys.Count = 3, "连续垂直循环保持横坐标和尺寸 " fixtureIndex "/" monitorIndex, results)
                baseline := PhysicalGeometry(testHwnd)
                xs := Map(), stable := true
                Loop 9 {
                    PositionWindow(testHwnd, "horizontal")
                    actual := PhysicalGeometry(testHwnd)
                    stable := stable && actual.y = baseline.y && actual.w = baseline.w && actual.h = baseline.h
                    xs[actual.x] := true
                }
                Assert(stable && xs.Count = 3, "无间隔水平连按不乱序 " fixtureIndex "/" monitorIndex, results)
                baseline := PhysicalGeometry(testHwnd)
                ys := Map()
                Loop 9 {
                    PositionWindow(testHwnd, "vertical")
                    actual := PhysicalGeometry(testHwnd)
                    stable := stable && actual.x = baseline.x && actual.w = baseline.w && actual.h = baseline.h
                    ys[actual.y] := true
                }
                Assert(stable && ys.Count = 3, "无间隔垂直连按不乱序 " fixtureIndex "/" monitorIndex, results)
            }
        }
        closingHwnd := fixtures[4].hwnd
        SendMessage(0x8002, 0, 0, , "ahk_id " closingHwnd)
        started := UptimeMs()
        PositionWindow(closingHwnd, "center")
        Assert(UptimeMs() - started < 250 && WinWaitClose("ahk_id " closingHwnd, , 1),
            "定位途中目标关闭不会卡住或报错", results)
        Assert(HideAndWait(hwnd) && !DllCall("IsWindowVisible", "Ptr", hwnd), "隐藏窗口并写恢复记录", results)
        Assert(!HideWindow(hwnd) && WT.windows.Count = 1, "重复隐藏不覆盖记录", results)
        Assert(HideAndWait(fixtures[2].hwnd), "收起第二个窗口", results)
        RestoreLatest()
        WaitForRestores()
        Assert(DllCall("IsWindowVisible", "Ptr", fixtures[2].hwnd)
            && !DllCall("IsWindowVisible", "Ptr", hwnd), "按收起顺序恢复最近窗口", results)
        WT.windows := Map()
        RecoverWindows()
        WaitForRestores()
        Assert(DllCall("IsWindowVisible", "Ptr", hwnd) && WT.windows.Count = 0,
            "从磁盘记录恢复", results)
        for position in [1, 2, 3] {
            Assert(HideAndWait(hwnd), "准备部分损坏记录 " position, results)
            valid := FileRead(WT.journal)
            other := fixtures[2].hwnd
            Assert(HideAndWait(other), "准备错误令牌窗口 " position, results)
            otherRecord := WT.windows[other]
            wrong := other "|" (otherRecord.token = 1 ? 2 : 1) "`n"
            bad := "18446744073709551617|1`r`n"
            raw := position = 1 ? bad valid wrong : position = 2 ? wrong bad valid : valid wrong bad
            FileOpen(WT.journal, "w", "UTF-8-RAW").Write(raw)
            WT.windows := Map()
            Assert(Throws(RecoverWindows) && WT.recoveryBlocked, "损坏时进入保护状态 " position, results)
            WaitForRestores()
            Assert(!WT.windows.Count && DllCall("IsWindowVisible", "Ptr", hwnd)
                && !DllCall("IsWindowVisible", "Ptr", other)
                && FileRead(WT.journal) == raw && FileGetSize(WT.journal) = StrLen(raw)
                && !HideWindow(hwnd, false), "恢复有效项并原样保留损坏文件 " position, results)
            WT.windows[other] := otherRecord
            RestoreWindow(other, false)
            WaitForRestores()
            WT.recoveryBlocked := false
            SaveJournal()
        }
        crashJournal := A_ScriptDir "\tests\crash.hidden"
        crashReady := A_ScriptDir "\tests\crash.ready"
        if FileExist(crashReady)
            FileDelete(crashReady)
        crashCommand := A_IsCompiled ? '"' A_ScriptFullPath '" --crash-host ' hwnd
            : '"' A_AhkPath '" "' A_ScriptFullPath '" --crash-host ' hwnd
        Run(crashCommand, , , &crashPid)
        Loop 100 {
            if FileExist(crashReady)
                break
            Sleep(50)
        }
        Assert(FileExist(crashReady) && !DllCall("IsWindowVisible", "Ptr", hwnd),
            "独立进程写入记录并隐藏测试窗口", results)
        ProcessClose(crashPid)
        ProcessWaitClose(crashPid, 5)
        normalJournal := WT.journal
        WT.journal := crashJournal
        RecoverWindows()
        WaitForRestores()
        WT.journal := normalJournal
        Assert(DllCall("IsWindowVisible", "Ptr", hwnd), "强制终止进程后仍可恢复窗口", results)
        originalJournal := WT.journal
        WT.journal := A_ScriptDir "\tests\missing-folder\blocked.hidden"
        Assert(!HideWindow(hwnd, false) && DllCall("IsWindowVisible", "Ptr", hwnd)
            && WT.windows.Count = 0, "写记录失败不会隐藏窗口", results)
        Assert(!DllCall("GetProp", "Ptr", hwnd, "Str", WT.prop, "Ptr"), "写入失败清除临时标记", results)
        WT.journal := originalJournal
        HideAndWait(hwnd)
        WinMaximize("ahk_id " fixtures[2].hwnd)
        HideAndWait(fixtures[2].hwnd)
        WT.gui := 0
        ShowManager()
        Assert(WT.startupChecked = -1, "窗口页不访问计划任务", results)
        RefreshStartup(false, UnavailableTaskFolder)
        WT.timeOption.Value := !WT.showTime
        Assert(WT.startupWarning && !WT.startupEnable.Enabled && ConfirmLeaveSettings("Discard")
            && !HasUnsavedSettings(), "首次读取任务失败仍可放弃其他修改", results)
        WinActivate("ahk_id " WT.gui.Hwnd)
        before := WinExist("A")
        RestoreAll(false)
        WaitForRestores()
        Assert(WinExist("A") = before, "批量恢复不抢焦点", results)
        Assert(WinGetMinMax("ahk_id " fixtures[2].hwnd) = 1, "恢复保持最大化状态", results)
        WinRestore("ahk_id " fixtures[2].hwnd)
        hungReady := A_ScriptDir "\tests\hung-" fixtures[1].pid ".ready"
        StallTestWindow(hwnd, hungReady)
        started := UptimeMs()
        rejected := !HideWindow(hwnd, false)
        elapsed := UptimeMs() - started
        Assert(rejected && elapsed < 250 && !WT.windows.Count && !WT.pendingHide.Count
            && !InStr(FileRead(WT.journal), hwnd "|") && DllCall("IsWindowVisible", "Ptr", hwnd),
            "无响应收起有界返回且不留记录 " elapsed "ms", results)
        Sleep(4550)
        started := UptimeMs()
        Assert(HideWindow(hwnd, false), "响应恢复后可再次收起", results)
        elapsed := UptimeMs() - started
        Assert(elapsed < 250, "正常收起提交耗时 " elapsed "ms", results)
        RestoreAll()
        WaitForRestores()
        Assert(!WT.windows.Count && DllCall("IsWindowVisible", "Ptr", hwnd), "刚提交收起即恢复不会丢失窗口", results)
        Assert(HideAndWait(hwnd), "准备恢复无响应测试", results)
        StallTestWindow(hwnd, hungReady)
        Assert(FileExist(hungReady), "测试窗口进入真实无响应状态", results)
        stalledGeometry := PhysicalGeometry(hwnd)
        beforeDpi := DllCall("GetThreadDpiAwarenessContext", "Ptr")
        beforeCritical := A_IsCritical
        started := UptimeMs()
        Assert(PositionWindow(hwnd, "center") = false && UptimeMs() - started < 250,
            "无响应定位有界返回且不提交移动", results)
        Assert(DllCall("AreDpiAwarenessContextsEqual", "Ptr", beforeDpi,
            "Ptr", DllCall("GetThreadDpiAwarenessContext", "Ptr")) && A_IsCritical = beforeCritical,
            "定位超时恢复线程 DPI 和 Critical 状态", results)
        started := UptimeMs()
        PositionWindow(fixtures[2].hwnd, "center")
        Assert(UptimeMs() - started < 250, "卡住一个窗口仍可定位另一个", results)
        started := UptimeMs()
        Assert(RestoreWindow(hwnd, false) && UptimeMs() - started < 500,
            "无响应窗口恢复请求不阻塞主线程", results)
        WT.list.Modify(1, "Select Focus")
        UpdateManagerButtons()
        Assert(InStr(WT.summary.Text, "正在恢复") && !WT.restoreAllButton.Enabled
            && !WT.restoreSelectedButton.Enabled, "仅有处理中项时同步进度和按钮", results)
        HideAndWait(fixtures[2].hwnd)
        Assert(WT.restoreAllButton.Enabled, "等待中仍可恢复其他窗口", results)
        RestoreWindow(fixtures[2].hwnd, false)
        deadline := UptimeMs() + 1000
        while WT.windows.Has(fixtures[2].hwnd) && UptimeMs() < deadline {
            Sleep(20)
            PollRestores()
        }
        Assert(!WT.windows.Has(fixtures[2].hwnd), "一个窗口卡住仍可恢复其他窗口", results)
        WaitForRestores()
        Assert(WT.windows.Has(hwnd) && InStr(FileRead(WT.journal), hwnd "|"),
            "无响应超时保留窗口与磁盘恢复记录", results)
        Sleep(1700)
        MaintainWindows()
        Assert(!WT.windows.Has(hwnd), "目标恢复响应后正常清理记录", results)
        resumedGeometry := PhysicalGeometry(hwnd)
        Assert(resumedGeometry.x = stalledGeometry.x && resumedGeometry.y = stalledGeometry.y,
            "目标恢复后不执行被跳过的旧定位", results)
        HideAndWait(hwnd)
        WT.list.Modify(1, "Select Focus")
        selection := WT.list.GetText(WT.list.GetNext(), 2)
        RefreshManager()
        Assert(WT.list.GetText(WT.list.GetNext(), 2) = selection, "无变化时不重建列表选择", results)
        DllCall("ShowWindow", "Ptr", hwnd, "Int", 8)
        MaintainWindows()
        Assert(WT.windows.Count = 0, "自动清理自行重新显示的窗口", results)
        HideWindow(hwnd)
        Assert(ManagerExit("Exit", 0) != 1 && DllCall("IsWindowVisible", "Ptr", hwnd),
            "正常退出恢复窗口", results)
        WT.keys := TestKeys()
        ShowStartup()
        checkedAt := WT.startupChecked
        EnsureStartupStatus()
        Assert(checkedAt >= 0 && WT.startupChecked = checkedAt, "自启页复用短时缓存", results)
        Sleep(30)
        RefreshStartup()
        Assert(WT.startupChecked > checkedAt, "手动检测绕过缓存", results)
        Assert(WT.startupStatus.Text != "" && !WT.startupEnable.Enabled && !WT.startupRepair.Enabled && !WT.startupRepair.Visible,
            "自启动状态界面及源码模式限制", results)
        WT.settings.Hide()
        ShowSettings()
        Assert(WT.controls.Length = 10, "全功能设置界面", results)
        service := ComObject("Schedule.Service")
        service.Connect()
        definition := StartupDefinition(service, StartupSID(), A_IsCompiled ? A_ScriptFullPath : A_AhkPath)
        path := definition.Actions.Item(1).Path
        Assert(StartupIssues(definition, path) = "", "正常任务定义通过健康检查", results)
        definition.Triggers.Item(1).Delay := "PT1H"
        Assert(InStr(StartupIssues(definition, path), "延迟"), "识别登录延迟异常", results)
        definition.Triggers.Item(1).Delay := "PT10S"
        definition.Settings.ExecutionTimeLimit := "PT1H"
        Assert(InStr(StartupIssues(definition, path), "时限"), "识别执行时限异常", results)
        definition.Settings.ExecutionTimeLimit := "PT0S"
        definition.Settings.DisallowStartIfOnBatteries := true
        Assert(InStr(StartupIssues(definition, path), "无法启动"), "识别电池启动限制", results)
        definition.Settings.DisallowStartIfOnBatteries := false
        definition.Settings.StopIfGoingOnBatteries := true
        Assert(InStr(StartupIssues(definition, path), "会停止"), "识别电池停止策略", results)
        definition.Settings.StopIfGoingOnBatteries := false
        definition.Actions.Item(1).WorkingDirectory := A_Temp
        Assert(InStr(StartupIssues(definition, path), "工作目录"), "识别存在但错误的工作目录", results)
        definition.Triggers.Item(1).Enabled := false
        Assert(InStr(StartupIssues(definition, path), "触发器"), "识别已停用登录触发器", results)
        definition.Actions.Item(1).Path := A_ScriptDir "\does-not-exist.exe"
        Assert(InStr(StartupIssues(definition, path), "不存在"), "识别失效自启路径", results)
        OpenSettings(2)
        settingsWindow := "ahk_id " WT.settings.Hwnd
        WinActivate(settingsWindow)
        Assert(WinWaitActive(settingsWindow,,2), "设置页处于前台后验证录制", results)
        c := WT.controls[1]
        c.display.Focus()
        StartRecording(c)
        ih := WT.recorder.hook
        RecordKey(ih, 0xA2, 0), RecordKey(ih, 0xA0, 0), RecordKey(ih, 9, 0)
        Assert(c.key = "^+Tab" && !WT.recorder, "解析 Ctrl+Shift+Tab 并结束录制", results)
        StartRecording(c)
        ih := WT.recorder.hook
        RecordKey(ih, 0xA2, 0), RecordKey(ih, 0xA4, 0), RecordKey(ih, 0x14, 0)
        Assert(c.key = "^!CapsLock" && !WT.recorder, "录制 CapsLock", results)
        StartRecording(c)
        ih := WT.recorder.hook
        RecordKey(ih, 0xA2, 0), RecordKeyUp(ih, 0xA2, 0), RecordKey(ih, 0x5B, 0), RecordKey(ih, 0x78, 0)
        Assert(c.key = "#F9", "录制 Win 及修饰键释放", results)
        StartRecording(c)
        ih := WT.recorder.hook
        RecordKey(ih, 0x1B, 0)
        Assert(!WT.recorder && c.key = "#F9", "Esc 取消录制保留原键", results)
        StartRecording(c)
        CloseSettings("Discard")
        Assert(!WT.recorder, "关闭设置停止键盘录制", results)
        ShowSettings()
        StartRecording(c)
        WT.settings.Hide()
        WatchRecording()
        Assert(!WT.recorder, "离开设置自动取消录制", results)
        ResumeHooks()
        Assert(!WT.hooksPaused, "松开按键后恢复钩子", results)
        status := {Text: ""}
        if FileExist(WT.ini)
            FileDelete(WT.ini)
        IniWrite("keep", WT.ini, "Other", "Test")
        controls := ControlsFor(TestKeys())
        Assert(SaveSettings(controls, status) && LoadKeys()[10] = "^!+F10", "十项配置保存并生效", results)
        Assert(IniRead(WT.ini, "Other", "Test") = "keep", "保存保留其他配置段", results)
        iniBefore := FileRead(WT.ini)
        controls[2].key := controls[1].key
        Assert(!SaveSettings(controls, status) && FileRead(WT.ini) = iniBefore
            && WT.keys[2] = "^!+F2", "冲突不修改磁盘或运行配置", results)
        controls := ControlsFor(TestKeys())
        originalIni := WT.ini
        WT.ini := A_ScriptDir "\tests\missing-folder\blocked.ini"
        controls[1].key := "^!+F11"
        Assert(!SaveSettings(controls, status) && WT.keys[1] = "^!+F1"
            && WT.bindings.Count = 10, "保存失败释放新注册并保留旧注册", results)
        WT.ini := originalIni
        StartKeys(duplicate)
        Assert(WT.keyErrors.Has(2) && SaveSettings(ControlsFor(duplicate), status, {process:1,time:1})
            && WT.keyErrors.Has(2) && LoadKeys()[2] = duplicate[2], "保存无关设置保留历史重复项", results)
        more := duplicate.Clone(), more[3] := duplicate[1]
        Assert(!SaveSettings(ControlsFor(more), status) && WT.failedKey = 3, "历史冲突不放行新增重复组合", results)
        Assert(SaveSettings(ControlsFor(TestKeys()), status), "修复历史重复后恢复绑定", results)
        IniWrite("invalid-key", WT.ini, "Hotkeys", "RepairTray")
        StartKeys()
        Assert(WT.bindings.Count = 9 && WT.keys[9] = "" && WT.keys[8] != "",
            "单项错误不使所有快捷键失效", results)
        Assert(IniRead(WT.ini, "Hotkeys", "RepairTray") = "invalid-key", "错误配置不被启动静默覆盖", results)
        Assert(SaveSettings(ControlsFor(WT.configuredKeys), status)
            && IniRead(WT.ini, "Hotkeys", "RepairTray") = "invalid-key",
            "保存其他设置保留暂不可用的原键位", results)
        UnregisterKeys()
        Assert(DllCall("RegisterHotKey", "Ptr", blocker.Hwnd, "Int", 902,
            "UInt", 7, "UInt", 0x74), "准备启动时快捷键冲突", results)
        StartKeys(TestKeys())
        Assert(WT.keys[5] = "" && WT.configuredKeys[5] = "^!+F5", "运行状态与用户配置分离", results)
        Assert(SaveSettings(ControlsFor(WT.configuredKeys), status)
            && IniRead(WT.ini, "Hotkeys", "Vertical") = "^!+F5", "临时冲突后保存不丢配置", results)
        kept := WT.bindings.Clone()
        RetryConfiguredKeys()
        Assert(WT.keyErrors.Has(5), "占用仍在时保留失败项", results)
        DllCall("UnregisterHotKey", "Ptr", blocker.Hwnd, "Int", 902)
        RetryConfiguredKeys()
        for signature, binding in kept
            Assert(WT.bindings[signature] = binding, "重新检测复用已生效绑定 " signature, results)
        Assert(WT.keys[5] = "^!+F5" && !WT.keyErrors.Count, "释放占用后可重试恢复原快捷键", results)
        controls := ControlsFor(TestKeys())
        SaveSettings(controls, status)
        ShowSettings()
        WT.startupEnable.Enabled := false ; 不允许 GUI 应用测试修改正式自启。
        FillSettings(WT.configuredKeys)
        WT.processOption.Value := false, WT.timeOption.Value := false
        Assert(ApplySettings() && IniRead(WT.ini, "Interface", "ShowProcess") = 0
            && !WT.showTime, "统一应用保存列表偏好", results)
        WT.processOption.Value := true
        CloseSettings("Discard")
        ShowSettings()
        Assert(!WT.processOption.Value, "取消丢弃未应用的选项", results)
        WT.startupEnable.Enabled := false
        WT.processOption.Value := true, WT.timeOption.Value := true
        Assert(ApplySettings(true) && !DllCall("IsWindowVisible", "Ptr", WT.settings.Hwnd),
            "确定应用后关闭设置", results)
        expectedHeights := [304, 268, 416, 292, 248]
        footerAligned := true
        for page in [1, 2, 3, 4, 5] {
            OpenSettings(page - 1)
            WT.settings.GetClientPos(,, &width, &height)
            config := page = 2 || page = 3
            row := config ? WT.configButtons.Clone() : [WT.closeButton]
            if config || page = 4
                row.Push(WT.keyStatus)
            if page = 1
                row.Push(WT.summary, WT.restoreSelectedButton, WT.restoreAllButton)
            footerAligned := footerAligned && width = 528 && height = expectedHeights[page]
            for member in row {
                member.GetPos(, &rowY, , &rowHeight)
                footerAligned := footerAligned && member.Visible && height - rowY = 39 && rowHeight = 24
            }
        }
        Assert(footerAligned, "五页页脚共享上下内边距，按钮和状态行对齐", results)
        OpenSettings(2)
        firstKey := WT.controls[1]
        lastKey := WT.controls[10]
        WT.settings.GetClientPos(,, &clientWidth, &clientHeight)
        lastKey.display.GetPos(, &lastY, , &rowHeight)
        WT.winF11Option.GetPos(, &compatY)
        WT.keyHeaders[2].GetPos(&headerX, &headerY, &headerW, &headerH)
        firstKey.display.GetPos(&fieldX, &fieldY, &fieldW)
        Assert(WT.keyHeaders[2].Visible && headerX = fieldX && headerW = fieldW
            && headerY + headerH <= fieldY && WT.compatInfo.Visible, "快捷键列标题与键位框对齐，兼容说明可见", results)
        Assert(clientWidth = 528 && clientHeight = 416 && lastY + rowHeight < compatY,
            "十项快捷键及兼容选项同屏且互不重叠", results)
        SendMessage(0xF5, 0, 0, firstKey.display.Hwnd)
        Sleep(80)
        Assert(WT.recorder && WT.recorder.control = firstKey && firstKey.state.Text = "录制中",
            "点击原生键位框开始录制", results)
        CancelRecording()
        settingsWindow := "ahk_id " WT.settings.Hwnd
        WinActivate(settingsWindow)
        Assert(WinWaitActive(settingsWindow, , 2), "激活设置窗口进行键盘验证", results)
        firstKey.display.Focus()
        Sleep(80)
        SendEvent("{Space down}")
        Sleep(40)
        SendEvent("{Space up}")
        Sleep(80)
        Assert(WT.recorder && WT.recorder.control = firstKey, "键盘聚焦后按空格开始录制", results)
        SendLevel(1)
        try SendEvent("^+{Tab}")
        finally SendLevel(0)
        Sleep(100)
        Assert(firstKey.key = "^+Tab" && !WT.recorder && DllCall("GetFocus", "Ptr") = firstKey.display.Hwnd,
            "前台录制 Ctrl+Shift+Tab 并保持键位框焦点", results)
        CancelRecording()
        Assert(firstKey.state.Text != "录制中", "取消录制后还原键位框和状态", results)
        ResetSettingsPage()
        Assert(WT.controls[5].key = "#F11" && WT.xboxSettings.Visible && !WT.winF11Option.Value,
            "恢复默认使用 Win+F11 并显示 Xbox 设置入口", results)
        WT.controls[5].enabled.Value := false
        RefreshKeyStates()
        Assert(!WT.xboxSettings.Visible && WT.controls[1].display.Visible, "停用 Win+F11 后隐藏 Xbox 设置入口", results)
        xboxKeys := TestKeys(), xboxKeys[6] := "#vk7A"
        FillSettings(xboxKeys)
        Assert(WT.xboxSettings.Visible && WT.winF11Option.Visible, "识别其他功能的 Win+F11 键位", results)
        OpenSettings(3)
        Assert(!WT.compatInfo.Visible && !WT.keyHeaders[1].Visible, "离开快捷键页隐藏列标题及兼容说明", results)
        Assert(!WT.xboxSettings.Visible, "诊断页不显示 Xbox 设置入口", results)
        OpenSettings(2)
        Assert(WT.xboxSettings.Visible, "切回快捷键页恢复 Xbox 设置入口", results)
        FillSettings(WT.configuredKeys)
        Assert(!WT.xboxSettings.Visible && WT.controls[1].display.Visible, "其他组合不隐藏键位框", results)
        WT.startupEnable.Enabled := false
        ownsWinF11 := DllCall("RegisterHotKey", "Ptr", blocker.Hwnd, "Int", 903, "UInt", 8, "UInt", 0x7A)
        Assert(ownsWinF11 || A_LastError = 1409, "准备 Win+F11 占用", results)
        StartKeys(xboxKeys)
        FillSettings(WT.configuredKeys)
        Assert(WT.keyErrors.Has(6) && !WT.winF11Hook, "普通注册保留 Win+F11 冲突", results)
        Assert(WT.controls[6].help.Visible && !WT.controls[6].state.Visible,
            "被占用的 Win+F11 在对应操作行提供原生帮助按钮", results)
        WT.timeOption.Value := !WT.showTime
        OpenSettings(3)
        Assert(WT.locateConflict.Enabled && InStr(WT.diagnosticValues[2].Text, "Win+F11"),
            "诊断概况显示实际快捷键冲突", results)
        LocateShortcutConflict()
        Assert(WT.tabs.Value = 3 && DllCall("GetFocus", "Ptr") = WT.controls[6].display.Hwnd
            && WT.timeOption.Value != WT.showTime && WT.configButtons[4].Enabled, "定位冲突聚焦实际键位并保留待应用设置", results)
        WT.timeOption.Value := WT.showTime
        WT.winF11Option.Value := true
        Assert(HasUnsavedSettings() && ConfirmLeaveSettings("Discard") && !WT.winF11Option.Value,
            "取消兼容模式编辑保留原值", results)
        WT.winF11Option.Value := true
        Assert(ApplySettings() && WT.bindings["8:122"].hook = "$#F11" && !WT.keyErrors.Has(6)
            && WT.bindings[ParseKey(xboxKeys[1]).signature].hook = ""
            && IniRead(WT.ini, "Hotkeys", "WinF11Compatibility") = "1", "兼容模式仅为 Win+F11 注册钩子", results)
        Assert(InStr(WT.diagnostics.Value, "已绑定（键盘钩子）"), "诊断显示实际钩子绑定", results)
        StartRecording(WT.controls[6])
        Assert(WT.hooksPaused && WT.recorder, "录制期间暂停快捷键钩子", results)
        CancelRecording()
        ResumeHooks()
        Assert(!WT.hooksPaused && WT.bindings["8:122"].hook = "$#F11", "结束录制后恢复兼容钩子", results)
        RetryConfiguredKeys()
        Assert(WT.bindings["8:122"].hook = "$#F11" && !WT.keyErrors.Has(6), "重新检测保留兼容钩子", results)
        WT.ini := A_ScriptDir "\tests\missing-folder\blocked.ini"
        WT.winF11Option.Value := false
        Assert(!ApplySettings() && WT.winF11Hook && WT.bindings["8:122"].hook = "$#F11",
            "关闭兼容模式写入失败时保留原钩子", results)
        Assert(WT.configButtons[4].Enabled, "写入失败保留可重试的应用按钮", results)
        WT.ini := originalIni
        WT.winF11Option.Value := false
        Assert(ApplySettings() && !WT.bindings.Has("8:122") && WT.keyErrors.Has(6)
            && LoadKeys()[6] = "#vk7A" && IniRead(WT.ini, "Hotkeys", "WinF11Compatibility") = "0",
            "关闭兼容模式后保留被占用的 Win+F11 配置", results)
        Assert(!WT.configButtons[4].Enabled, "保存后应用按钮恢复禁用", results)
        if ownsWinF11
            DllCall("UnregisterHotKey", "Ptr", blocker.Hwnd, "Int", 903)
        WT.winF11Option.Value := true
        FillSettings(TestKeys())
        Assert(ApplySettings() && InStr(WT.diagnostics.Value, "当前无生效绑定"),
            "诊断区分兼容模式开启但未绑定", results)
        WT.winF11Option.Value := false
        Assert(ApplySettings(), "还原兼容模式测试状态", results)
        Assert(SaveSettings(ControlsFor(TestKeys()), status), "还原其他回归的测试键位", results)
        FillSettings(WT.configuredKeys)
        WT.controls[4].enabled.Value := false
        RefreshKeyStates()
        Assert(WT.controls[4].state.Text = "待停用", "未应用的停用状态", results)
        WT.controls[4].enabled.Value := true
        WT.controls[4].key := "^!+F24"
        RefreshKeyStates()
        Assert(WT.controls[4].state.Text = "待修改", "未应用的改键状态", results)
        FillSettings(WT.configuredKeys)
        choice := WT.startupEnable.Value
        WT.startupEnable.Value := !choice
        RefreshStartup()
        Assert(WT.startupEnable.Value = !choice, "重新检测保留未应用自启选择", results)
        SyncStartupChoice(true, true)
        SyncStartupChoice(false)
        Assert(!WT.startupBaseline && !WT.startupEnable.Value && !HasUnsavedSettings(),
            "外部停用自启后同步未编辑的勾选，不产生待保存修改", results)
        SyncStartupChoice(true)
        Assert(WT.startupBaseline && WT.startupEnable.Value, "外部启用自启后同步未编辑的勾选", results)
        OpenSettings(1)
        ResetSettingsPage()
        Assert(WT.startupEnable.Value && !WT.configButtons[4].Enabled && InStr(WT.keyStatus.Text, "无需应用"),
            "恢复默认尊重只读自启且提示与按钮一致", results)
        OpenSettings(2)
        StartRecording(WT.controls[1])
        ShowManager()
        Assert(!WT.recorder && WT.controls[1].state.Text != "录制中", "从外部入口切页立即结束录制", results)
        RefreshStartup(true)
        OpenSettings(4)
        Assert(!WT.resetButton.Enabled, "关于页禁用恢复默认", results)
        OpenSettings(2)
        Assert(WT.resetButton.Enabled, "配置页可恢复默认", results)
        WT.controls[4].enabled.Value := false
        WT.processOption.Value := false
        ShowManager()
        Assert(WT.gui.Hwnd = WT.settings.Hwnd && WT.tabs.Value = 1,
            "窗口管理与设置共用单一窗口", results)
        Assert(!WT.okButton.Visible && WT.closeButton.Visible && !WT.keyStatus.Visible,
            "窗口页不显示配置提交按钮", results)
        OpenSettings(2)
        Assert(!WT.controls[4].enabled.Value && !WT.processOption.Value,
            "切换窗口页保留未保存的配置", results)
        Assert(WT.okButton.Visible && !WT.closeButton.Visible,
            "配置页恢复应用与取消入口", results)
        FillSettings(WT.configuredKeys)
        WT.processOption.Value := WT.showProcess
        Assert(Throws(ConfigureStartup.Bind(true, "")), "预览入口禁止修改正式自启", results)
        WT.controls[7].key := ""
        WT.controls[7].enabled.Value := true
        RefreshKeyStates()
        Assert(WT.controls[7].state.Text = "待录制", "勾选空键位提示待录制", results)
        OpenSettings(1)
        Assert(!ApplySettings(true) && WT.tabs.Value = 3 && DllCall("GetFocus", "Ptr") = WT.controls[7].display.Hwnd,
            "常规页确定失败自动聚焦缺少键位的操作", results)
        FillSettings(WT.configuredKeys)
        WT.processOption.Value := !WT.showProcess
        ShowManager()
        Assert(HasUnsavedSettings() && !CloseSettings("Cancel")
            && DllCall("IsWindowVisible", "Ptr", WT.settings.Hwnd), "取消关闭保留未保存配置", results)
        Assert(CloseSettings("Save") && WT.showProcess = !!WT.processOption.Value,
            "关闭时可保存配置", results)
        OpenSettings(2)
        WT.controls[7].key := ""
        WT.controls[7].enabled.Value := true
        ShowManager()
        Assert(!CloseSettings("Save") && WT.tabs.Value = 3
            && InStr(WT.keyStatus.Text, "录制快捷键"), "跨页保存失败保留具体原因", results)
        Assert(WinActive(settingsWindow) && DllCall("GetFocus", "Ptr") = WT.controls[7].display.Hwnd,
            "跨页保存失败后聚焦出错键位框", results)
        FillSettings(WT.configuredKeys)
        WT.timeOption.Value := !WT.showTime
        Assert(ManagerExit("Exit", 0, "Cancel") = 1 && HasUnsavedSettings(),
            "主动退出可取消并保留未保存设置", results)
        Assert(ConfirmLeaveSettings("Discard") && !HasUnsavedSettings(),
            "放弃后不会重复提示未保存", results)
        WT.timeOption.Value := !WT.showTime
        Assert(ConfirmLeaveSettings("Save") && !HasUnsavedSettings(),
            "退出与关闭共用保存流程", results)
        OpenSettings(1)
        WT.keyStatus.Text := "已保存并生效。"
        OpenSettings(2)
        WT.timeOption.Value := !WT.showTime
        OpenSettings(1)
        Assert(WT.keyStatus.Text = "有未应用的修改" && WT.configButtons[4].Enabled, "切页后待应用优先于旧成功信息", results)
        ConfirmLeaveSettings("Discard")
        workingDirectory := A_WorkingDir
        try {
            SetWorkingDir(A_Temp)
            Assert(StrLen(ReadLicense()) > 1000, "其他工作目录下可读取许可证", results)
        } finally {
            SetWorkingDir(workingDirectory)
        }
        OpenSettings(2)
        WT.keyStatus.Text := "快捷键页测试提示"
        OpenSettings(3)
        Assert(!InStr(WT.keyStatus.Text, "快捷键页测试提示"), "诊断页不沿用配置页提示", results)
        WT.settings.GetClientPos(,, &width, &height)
        Assert(width = 528 && height = 292 && WT.diagnosticValues[1].Visible && !WT.diagnostics.Visible,
            "诊断页采用紧凑客户区并默认展示概况", results)
        secret := "C:\Users\PrivateName\私人窗口.txt"
        originalError := WT.lastError
        WT.lastError := secret
        RefreshDiagnostics()
        Assert(InStr(WT.diagnostics.Value, secret) && !InStr(SafeDiagnostics(), "PrivateName")
            && !InStr(SafeDiagnostics(), "私人窗口") && !InStr(SafeDiagnostics(), ":\")
            && InStr(SafeDiagnostics(), WT.version), "脱敏信息仅含允许字段", results)
        WT.lastError := originalError
        RefreshDiagnostics()
        WT.diagnosticTabs.Value := 2
        ShowDiagnosticView()
        Assert(HideWindow(hwnd, false) && InStr(WT.diagnosticValues[5].Text, "1 个已收起"), "诊断页实时同步收起数量", results)
        RestoreAll(false)
        WaitForRestores()
        Assert(InStr(WT.diagnosticValues[5].Text, "0 个已收起"), "诊断页实时同步恢复数量", results)
        SendMessage(0xB1, 0, 2, WT.diagnostics.Hwnd)
        RefreshDiagnostics()
        Assert(SendMessage(0xB0, 0, 0, WT.diagnostics.Hwnd) = 0x20000, "诊断内容未变化时保留选区", results)
        Assert(WT.diagnostics.Visible && !WT.diagnosticValues[1].Visible
            && SendMessage(0xB0, 0, 0, WT.diagnostics.Hwnd) = 0x20000
            && InStr(WT.diagnostics.Value, WT.log), "详细信息可选取且保留实际日志路径", results)
        OpenSettings(2)
        Assert(!WT.diagnosticTabs.Visible && !WT.diagnostics.Visible, "离开诊断页隐藏二级控件", results)
        Assert(WT.keyStatus.Text = "快捷键页测试提示", "切回页面保留本页提示", results)
        Assert(!WT.releaseButton.Visible, "其他页隐藏关于页的发布页按钮", results)
        OpenSettings(4)
        ShowLicense()
        Assert(SendMessage(0xB0, 0, 0, WT.licenseText.Hwnd) = 0, "许可证打开时正文未选中", results)
        WT.licenseGui.Hide()
        Assert(WT.versionLabel.Visible && WT.versionLabel.Text = WT.version, "关于页单独显示运行版本", results)
        Assert(WT.aboutIcon.Visible && FileExist(AppIconPath()), "关于页实际加载程序图标", results)
        WT.updateButton.GetPos(&updateX, &updateY)
        WT.releaseButton.GetPos(&releaseX, &releaseY)
        WT.updateStatus.GetPos(, &feedbackY)
        Assert(WT.releaseButton.Visible && updateY = releaseY && updateX < releaseX && feedbackY > releaseY,
            "检查前已并排显示更新和发布页按钮，反馈在下方", results)
        WT.settings.GetClientPos(,, &width, &height)
        Assert(width = 528 && height = 248 && WT.updateButton.Visible, "关于页采用紧凑客户区并保留更新入口", results)
        WT.updateRequest := {Status: 200, ResponseText: '{"tag_name":"v9.9.9"}'}
        FinishUpdateCheck()
        Assert(InStr(WT.updateStatus.Text, "9.9.9") && WT.releaseButton.Visible && WT.updateButton.Enabled,
            "手动更新的异步完成状态保留文本与发布页", results)
        FinishUpdateCheck("测试网络失败")
        WT.updateButton.GetPos(&finalUpdateX, &finalUpdateY)
        WT.releaseButton.GetPos(&finalReleaseX, &finalReleaseY)
        Assert(WT.releaseButton.Visible && WT.updateButton.Enabled && WT.updateStatus.Text = "测试网络失败"
            && finalUpdateX = updateX && finalUpdateY = updateY && finalReleaseX = releaseX && finalReleaseY = releaseY,
            "更新失败保留发布页入口及按钮位置", results)
        ShowLicense()
        Assert(StrLen(WT.licenseGui["Edit1"].Value) > 1000, "内置许可证可独立查看", results)
        WT.licenseGui.Hide()
        Critical("On")
        actualWindows := WT.windows
        WT.windows := Map()
        Loop 40
            WT.windows[-100000 - A_Index] := {title: "测试窗口 " A_Index}
        WT.snapshot := ""
        ShowManager()
        Assert(ManagerColumnsFit(), "垂直滚动条出现时默认列宽铺满", results)
        Loop 65
            WT.icons["test-" A_Index] := 0
        WT.windows[-100001].title := "更新"
        RefreshManager()
        Assert(WT.icons.Count >= 65, "非空列表保留程序图标缓存", results)
        WT.windows := Map()
        RefreshManager()
        Assert(ManagerColumnsFit(), "垂直滚动条消失后标题列补足空间", results)
        Assert(!WT.icons.Count && !DllCall("comctl32\ImageList_GetImageCount", "Ptr", WT.imageList),
            "空列表回收过大的程序图标缓存", results)
        Loop 40
            WT.windows[-100000 - A_Index] := {title: "测试窗口 " A_Index}
        RefreshManager()
        WT.list.Modify(25, "Select Focus")
        selectedHandle := Integer(WT.list.GetText(25, 2))
        SendMessage(0x1013, 24, 0, WT.list.Hwnd)
        top := SendMessage(0x1027, 0, 0, WT.list.Hwnd)
        WT.list.ModifyCol(1, 173)
        WT.windows[selectedHandle].title := "标题已更新"
        RefreshManager()
        Assert(WT.list.GetNext() = 25 && WT.list.GetText(25, 1) = "标题已更新",
            "逐行更新保持选中项", results)
        WT.windows[selectedHandle].title := "demo"
        RefreshManager()
        WT.windows[selectedHandle].title := "DEMO"
        RefreshManager()
        Assert(WT.list.GetText(25, 1) == "DEMO", "区分仅大小写变化的标题", results)
        Assert(SendMessage(0x1027, 0, 0, WT.list.Hwnd) = top,
            "标题刷新保持滚动位置", results)
        Assert(Abs(SendMessage(0x101D, 0, 0, WT.list.Hwnd) - Round(173 * A_ScreenDPI / 96)) <= 1,
            "列表刷新保持手动列宽", results)
        WT.windows := actualWindows
        RefreshManager()
        SaveManagerWidths()
        savedWidths := IniRead(WT.ini, "Interface", "ColumnWidths", "")
        Assert(savedWidths != "" && !ReadManagerWidths("bad", true, true)
            && !ReadManagerWidths("173,0,76", true, true), "保存手调列宽并拒绝错误配置", results)
        WT.listLayout := ""
        ApplyListPreferences()
        Assert(Abs(SendMessage(0x101D, 0, 0, WT.list.Hwnd) - SettingsScale(173)) <= 1, "重建列表读回逻辑列宽", results)
        Critical("Off")
        OpenSettings(1)
        ResetSettingsPage()
        Assert(WT.resetWidths && ConfirmLeaveSettings("Discard") && !WT.resetWidths
            && WT.manualWidths = savedWidths, "放弃本页重置保留手动列宽", results)
        ResetSettingsPage()
        Assert(ApplySettings() && WT.manualWidths = "" && IniRead(WT.ini, "Interface", "ColumnWidths", "") = "",
            "应用本页默认恢复自动列宽", results)
        CloseSettings("Discard")
        ShowManager()
        WT.settings.GetClientPos(,, &clientWidth, &clientHeight)
        Assert(clientWidth = 528 && clientHeight = 304, "窗口页采用紧凑客户区尺寸", results)
        if !WT.uiHighContrast
            Assert(SendMessage(0x1000, 0, 0, WT.list.Hwnd) = 0xFFFFFF
                && SendMessage(0x1025, 0, 0, WT.list.Hwnd) = 0xFFFFFF, "列表正文与文字背景均为白色", results)
        previousErrors := WT.keyErrors
        try {
            WT.keyErrors := Map(1, "测试注册失败")
            UpdateSummary()
            Assert(InStr(WT.summary.Text, "个窗口 · 1 项键位不可用") && !InStr(WT.summary.Text, "`n"),
                "窗口计数与键位异常在同一行清晰分隔", results)
        } finally {
            WT.keyErrors := previousErrors
            UpdateSummary()
        }
        frameAligned := true
        for page in [4, 0, 1, 2, 3, 4, 0] {
            OpenSettings(page)
            navRect := Buffer(16), paneRect := Buffer(16)
            DllCall("GetWindowRect", "Ptr", WT.tabs.Hwnd, "Ptr", navRect)
            DllCall("GetWindowRect", "Ptr", WT.settingsPane.Hwnd, "Ptr", paneRect)
            frameAligned := frameAligned && NumGet(navRect, 12, "Int") = NumGet(paneRect, 4, "Int")
                && NumGet(paneRect, 12, "Int") - NumGet(paneRect, 4, "Int") = SettingsScale(expectedHeights[page + 1] - 36 - 9)
        }
        Assert(frameAligned, "反复切换五页时标签与页框相接且页框高度同步", results)
        OpenSettings(2)
        WT.settings.Show("w460 h275")
        LayoutSettingsViewport()
        Assert(WT.viewport.maxY > 0 && WT.viewport.maxX > 0, "窄矮客户区启用双向滚动", results)
        WT.configButtons[4].GetPos(,&fixedY)
        SettingsScroll(7,0,0x115,WT.settings.Hwnd)
        WT.winF11Option.GetPos(,&compactY,,&compactH)
        WT.configButtons[4].GetPos(,&footerY)
        Assert(compactY >= WTSettingsLayout.frameTop && compactY+compactH <= footerY && fixedY = footerY,
            "滚到兼容选项时页脚保持可达", results)
        WT.controls[1].display.Focus()
        RevealSettingsFocus()
        WT.controls[1].display.GetPos(,&firstY)
        Assert(firstY >= WTSettingsLayout.frameTop, "键盘焦点带动小工作区内容回滚", results)
        OpenSettings(0)
        settingsTarget := "ahk_id " WT.settings.Hwnd
        WinGetPos(&originalX, &originalY,,, settingsTarget)
        if GetWorkArea(WT.settings.Hwnd, &areaL, &areaT, &areaR, &areaB) {
            WinMove(originalX, areaB - 20,,, settingsTarget)
            FitSettingsToWorkArea()
            WinGetPos(&fittedX, &fittedY, &fittedW, &fittedH, settingsTarget)
            Assert(fittedX >= areaL && fittedY >= areaT && fittedX + fittedW <= areaR && fittedY + fittedH <= areaB,
                "窗口外框限制在显示器工作区", results)
            WinMove(originalX, originalY,,, settingsTarget)
        }
        Assert(!WT.restoreAllButton.Enabled && !WT.restoreSelectedButton.Enabled,
            "空列表禁用恢复按钮", results)
        Assert(InStr(WT.emptyManagerHint, AppliedKeyLabel(1)), "空列表使用生效的收起绑定", results)
        oldError := WT.lastError
        WT.lastError := "历史测试错误"
        WT.activeIssues.Clear()
        UpdateSummary()
        Assert(!InStr(WT.summary.Text, "异常"), "历史错误不冒充当前故障", results)
        WT.activeIssues["restore:0"] := "测试恢复错误"
        UpdateSummary()
        Assert(InStr(WT.summary.Text, "异常"), "当前故障显示提醒", results)
        FinishRestore(0)
        Assert(!WT.activeIssues.Count && WT.lastError = "历史测试错误",
            "恢复成功清除故障但保留历史", results)
        WT.lastError := oldError
        WT.showProcess := true, WT.showTime := true
        ApplyListPreferences()
        WT.showProcess := false, WT.showTime := false
        ApplyListPreferences()
        width := SendMessage(0x101D, 0, 0, WT.list.Hwnd)
        Assert(ManagerColumnsFit(), "仅显示标题时无预留空列", results)
        Assert(width > Round(470 * A_ScreenDPI / 96), "隐藏附属列后标题填满", results)
        WT.showProcess := true, WT.showTime := true
        ApplyListPreferences()
        A_IconHidden := true
        Assert(!TrayExists() && EnsureTray() && TrayExists(), "检测托盘丢失并重建", results)
        UnregisterKeys()
        IniWrite("#F11", WT.ini, "Hotkeys", "Vertical")
        IniWrite("1", WT.ini, "Hotkeys", "WinF11Compatibility")
        InitManager()
        Assert(WT.mutex && TrayExists(), "完整启动初始化", results)
        Assert(WT.winF11Hook && WT.bindings["8:122"].hook = "$#F11" && WT.keys[5] = "#F11",
            "启动初始化从磁盘恢复兼容模式和绑定", results)
        Assert(StrLen(A_IconTip) <= 127 && InStr(A_IconTip, "WindowTool " WT.version)
            && InStr(A_IconTip, "已收起窗口：0") && InStr(A_IconTip, AppliedKeyLabel(1)),
            "托盘提示使用版本、数量和生效绑定", results)
        tip := A_IconTip
        WT.controls[1].key := "^!+F24"
        UpdateSummary()
        Assert(A_IconTip = tip, "待应用键位不进入托盘提示", results)
        FillSettings(WT.configuredKeys)
        originalKeys := WT.configuredKeys.Clone(), changedKeys := originalKeys.Clone()
        changedKeys[1] := "^!+F24"
        Assert(SaveSettings(ControlsFor(changedKeys), WT.keyStatus)
            && InStr(A_IconTip, "收起窗口：Ctrl+Alt+Shift+F24"), "成功应用改键后刷新托盘提示", results)
        rejectedKeys := changedKeys.Clone(), rejectedKeys[1] := rejectedKeys[2]
        Assert(!SaveSettings(ControlsFor(rejectedKeys), WT.keyStatus)
            && InStr(A_IconTip, "收起窗口：Ctrl+Alt+Shift+F24"), "保存失败保留旧绑定和托盘提示", results)
        SaveSettings(ControlsFor(originalKeys), WT.keyStatus)
        savedKeys := WT.keys, savedErrors := WT.keyErrors
        try {
            WT.keys := savedKeys.Clone(), WT.keys[1] := "", WT.keys[2] := ""
            WT.keyErrors := Map(1, "测试注册失败")
            tip := BuildTrayTip()
            Assert(InStr(tip, "收起窗口：不可用") && InStr(tip, "恢复窗口：停用"),
                "托盘提示区分注册失败与停用", results)
        } finally WT.keys := savedKeys, WT.keyErrors := savedErrors
        CloseSettings("Discard")
        WT.gui.Hide()
        command := A_IsCompiled ? '"' A_ScriptFullPath '" --probe'
            : '"' A_AhkPath '" "' A_ScriptFullPath '" --probe'
        Run(command, , , &probePid)
        ProcessWaitClose(probePid, 10)
        Sleep(150)
        Assert(!ProcessExist(probePid) && DllCall("IsWindowVisible", "Ptr", WT.gui.Hwnd),
            "再次启动打开原实例", results)
        A_IconHidden := true
        DllCall("PostMessage", "Ptr", A_ScriptHwnd, "UInt", WT.taskbarMsg, "Ptr", 0, "Ptr", 0)
        Sleep(150)
        Assert(TrayExists() && A_IconTip = BuildTrayTip(), "任务栏重建通知恢复图标及动态提示", results)
        Assert(HideWindow(hwnd, false) && InStr(A_IconTip, "已收起窗口：1"),
            "收起后更新托盘计数", results)
        RestoreWindow(hwnd, false)
        Sleep(120)
        Assert(!WT.windows.Count && InStr(A_IconTip, "已收起窗口：0"),
            "恢复后更新托盘计数", results)
        ; 损坏的记录不能被新收起操作覆盖。
        FileOpen(WT.journal, "w", "UTF-8").Write(hwnd "|0`n")
        Assert(Throws(RecoverWindows), "拒绝零令牌，防止误恢复其他窗口", results)
        WT.recoveryBlocked := true
        corrupt := FileRead(WT.journal)
        Assert(!HideWindow(hwnd, false) && FileRead(WT.journal) = corrupt,
            "恢复记录损坏时禁止覆盖", results)
        WT.recoveryBlocked := false
        SaveJournal()
        HideWindow(hwnd)
        ProcessClose(fixtures[1].pid)
        ProcessWaitClose(fixtures[1].pid, 5)
        WinWaitClose("ahk_id " hwnd, , 5)
        MaintainWindows()
        Assert(WT.windows.Count = 0, "自动清理已关闭的隐藏窗口", results)
        FileAppend("PASS " results.Length " checks`n" JoinResults(results), output, "UTF-8")
    } catch Error as e {
        FileAppend("FAIL " e.Message "`n" e.Stack "`n" JoinResults(results), output, "UTF-8")
        failed := true
    } finally {
        WT.recoveryBlocked := false
        CancelRecording()
        RestoreAll()
        UnregisterKeys()
        if IsObject(blocker)
            blocker.Destroy()
        for fixture in fixtures {
            try ProcessClose(fixture.pid)
        }
        if IsSet(crashPid) {
            try ProcessClose(crashPid)
        }
    }
    ExitApp(IsSet(failed) ? 1 : 0)
}

; 后台检查不显示界面、不注册热键。用模拟绑定测试保存，禁止触及正式配置。
RunBackgroundTests() {
    global WT
    A_IconHidden := true
    root := A_ScriptDir "\tests\background-" DllCall("GetCurrentProcessId")
    WT.ini := root ".ini", WT.journal := root ".hidden", WT.log := root ".log"
    WT.prop := "Kirara.WindowTool.Background." DllCall("GetCurrentProcessId")
    output := A_ScriptDir "\tests\background-results.txt"
    results := [], success := false
    try {
        DetectHiddenWindows(true)
        WT.keys := ["","","","","","","","","",""]
        WT.configuredKeys := WT.keys.Clone()
        EnsureSettingsWindow()
        FillSettings(WT.keys)
        WT.tabs.Value := 1
        WT.processOption.Value := WT.showProcess, WT.timeOption.Value := WT.showTime
        EnsureStartupStatus()
        Assert(WT.startupChecked = -1 && !DllCall("IsWindowVisible", "Ptr", WT.settings.Hwnd),
            "窗口页不查询任务，不显示测试界面", results)
        RefreshStartup(false, UnavailableTaskFolder)
        WT.timeOption.Value := !WT.showTime
        Assert(WT.startupWarning && !WT.startupEnable.Enabled && ConfirmLeaveSettings("Discard")
            && !HasUnsavedSettings(), "首次自启读取失败后安全放弃编辑", results)
        WT.tabs.Value := 2
        EnsureStartupStatus()
        stamp := WT.startupChecked
        Sleep(30)
        EnsureStartupStatus()
        Assert(stamp >= 0 && stamp = WT.startupChecked && !WT.startupEnable.Enabled, "只读状态复用缓存", results)
        RefreshStartup()
        Assert(WT.startupChecked > stamp, "主动检测绕过缓存", results)
        TestStartupConfirmation(results)
        ; 模拟可编辑时用户更改了自启，随后任务服务不可用。不调用真实任务写入。
        for baseline in [false, true] {
            SyncStartupChoice(baseline, true)
            WT.startupEnable.Enabled := true
            WT.startupEnable.Value := !baseline
            RefreshStartup(false, UnavailableTaskFolder)
            Assert(HasUnsavedSettings() && WT.configButtons[4].Enabled && !WT.startupEnable.Enabled,
                "检测失败保留自启待办 " baseline, results)
            WT.timeOption.Value := !WT.showTime
            expected := WT.timeOption.Value
            Assert(!ApplySettings(true) && WT.showTime = expected && HasUnsavedSettings()
                && InStr(WT.keyStatus.Text, "自启") && WT.startupEnable.Value != baseline,
                "部分保存明确提示且不能静默关闭 " baseline, results)
            Assert(!ConfirmLeaveSettings("Save") && HasUnsavedSettings(), "退出保存不能忽略自启 " baseline, results)
            Assert(InStr(WT.pageMessages.Get(2, ""), "自启未") && !WT.pageMessages.Get(3, ""),
                "自启失败只记录在常规页 " baseline, results)
            RefreshStartup()
            Assert(WT.pageMessages.Get(2, "") = "", "成功重新检测后清除过期失败提示 " baseline, results)
            SyncStartupChoice(baseline, true)
            WT.startupEnable.Value := !baseline
            SyncStartupChoice(baseline)
            Assert(HasUnsavedSettings() && WT.startupEnable.Value != baseline, "恢复读取保留原选择 " baseline, results)
            SyncStartupChoice(!baseline)
            Assert(!HasUnsavedSettings(), "实际任务与选择一致时清除待办 " baseline, results)
            WT.startupEnable.Value := baseline
            RefreshStartup(false, UnavailableTaskFolder)
            Assert(ConfirmLeaveSettings("Discard") && !HasUnsavedSettings()
                && WT.startupEnable.Value = WT.startupBaseline, "不可读时可明确放弃自启修改 " baseline, results)
        }
        RefreshStartup(true)
        WT.nextKeyId := 0xBFFF
        WT.bindings["7:112"] := {id:0x2000, hook:"", action:1}
        Assert(NextKeyId([{id:0x2001}]) = 0x2002, "编号回绕跳过使用中和预留项", results)
        Assert(RegisteredAction(0x2000, 112 << 16 | 7) = 1 && !RegisteredAction(0x2000, 113 << 16 | 7)
            && !RegisteredAction(0x2001, 112 << 16 | 7), "热键消息同时校验编号和组合", results)
        WT.keys[1] := "^!+F1"
        WT.configuredKeys[1] := WT.keys[1], WT.configuredKeys[2] := "+!^F1"
        WT.keyErrors[2] := "测试重复"
        FillSettings(WT.configuredKeys)
        invalid := ControlsFor(WT.configuredKeys)
        invalid[6].enabled.Value := true
        Assert(!SaveSettings(invalid, WT.keyStatus) && WT.failedKey = 6, "未录制的启用项定位到对应行", results)
        WT.timeOption.Value := false
        Assert(ApplySettings() && WT.keyErrors.Has(2) && LoadKeys()[2] = "+!^F1" && !WT.showTime,
            "既有重复键不阻止更改列表设置", results)
        before := FileRead(WT.ini)
        keys := WT.configuredKeys.Clone(), keys[3] := keys[1]
        Assert(!SaveSettings(ControlsFor(keys), WT.keyStatus) && WT.failedKey = 3 && FileRead(WT.ini) == before,
            "新重复项定位且不覆盖配置", results)
        WT.windows[42] := {title:"demo"}
        RefreshManager()
        WT.windows[42].title := "DEMO"
        RefreshManager()
        Assert(WT.list.GetText(1,1) == "DEMO", "更新仅大小写不同的标题", results)
        WT.pendingRestore[42] := {started:UptimeMs(),activate:false}
        UpdateQueueStatus()
        Assert(!WT.restoreAllButton.Enabled && InStr(WT.summary.Text, "正在恢复"), "恢复队列同步按钮和提示", results)
        PollRestores()
        Assert(!WT.windows.Count && !WT.pendingRestore.Count, "恢复时失效句柄安全清理", results)
        WT.list.ModifyCol(1, 173)
        SaveManagerWidths()
        saved := WT.manualWidths
        Assert(saved != "" && !ReadManagerWidths("0,0,0", true, false)
            && !ReadManagerWidths("173,137,76", true, false), "列宽校验与保存", results)
        WT.listLayout := ""
        ApplyListPreferences()
        Assert(Abs(SendMessage(0x101D, 0, 0, WT.list.Hwnd) - SettingsScale(173)) <= 1,
            "按当前缩放还原列宽", results)
        ResetSettingsPage()
        Assert(WT.resetWidths && ConfirmLeaveSettings("Discard") && !WT.resetWidths
            && WT.manualWidths = saved, "取消不重置列宽", results)
        ResetSettingsPage()
        Assert(ApplySettings() && WT.manualWidths = "" && IniRead(WT.ini, "Interface", "ColumnWidths", "") = "",
            "恢复默认清除列宽", results)
        testWindow := Gui()
        ; 使用不可见父窗口中的控件模拟超时后才完成的隐藏，不激活桌面窗口。
        late := testWindow.AddText("Hidden", "延迟").Hwnd
        DllCall("SetProp", "Ptr", late, "Str", WT.prop, "Ptr", 24)
        WT.windows[late] := {title:"延迟", token:24}
        WT.pendingHide[late] := {started:UptimeMs()-3100,cancel:false,activate:false}
        SaveJournal()
        PollRestores()
        Assert(!WT.pendingHide.Has(late) && WT.pendingRestore.Has(late)
            && InStr(FileRead(WT.journal), late "|"), "超时后才收起时请求补偿恢复并保留记录", results)
        WT.pendingRestore[late].started := UptimeMs()-3100
        PollRestores()
        Assert(CanRestore(late) && WT.restoreAllButton.Enabled && WT.activeIssues.Has("restore:" late)
            && InStr(FileRead(WT.journal), late "|"), "恢复超时保留磁盘记录并允许重试", results)
        FinishRestore(late)
        hwnd := testWindow.Hwnd
        DllCall("SetProp", "Ptr", hwnd, "Str", WT.prop, "Ptr", 25)
        WT.windows[hwnd] := {title:"临时", token:25, order:2}
        WT.pendingHide[hwnd] := {started:UptimeMs(),cancel:false,activate:false}
        SaveJournal()
        MaintainWindows()
        Assert(WT.windows.Has(hwnd) && !HasRestorableWindows(), "维护不丢弃正在收起的记录", results)
        older := testWindow.AddText("Hidden", "较早").Hwnd
        DllCall("SetProp", "Ptr", older, "Str", WT.prop, "Ptr", 27)
        WT.windows[older] := {title:"较早", token:27, order:1}
        Assert(CanRequestLatest(hwnd) && !CanRestore(hwnd), "收起中允许提前请求恢复最近", results)
        RestoreLatest()
        Assert(WT.pendingHide[hwnd].cancel && WT.pendingHide[hwnd].activate
            && !WT.pendingRestore.Count && CanRestore(older), "优先撤销最新收起，不误恢复较早项", results)
        FinishRestore(older)
        RestoreLatest()
        Assert(!CanRequestLatest(hwnd) && !WT.pendingRestore.Count
            && InStr(FileRead(WT.journal), hwnd "|"), "重复请求不重复排队且保留恢复记录", results)
        testWindow.Destroy()
        PollRestores()
        Assert(!WT.windows.Count && !WT.pendingHide.Count && FileRead(WT.journal) = "",
            "收起途中关闭后清理令牌与记录", results)
        parent := Gui()
        pending := parent.AddText("Hidden", "确认隐藏").Hwnd
        DllCall("SetProp", "Ptr", pending, "Str", WT.prop, "Ptr", 28)
        WT.windows[pending] := {title:"确认隐藏", token:28, order:3}
        WT.pendingHide[pending] := {started:UptimeMs(),cancel:false,activate:false}
        SaveJournal()
        RestoreLatest()
        PollRestores()
        Assert(!WT.pendingHide.Has(pending) && WT.pendingRestore[pending].activate
            && InStr(FileRead(WT.journal), pending "|"), "确认隐藏后转入带激活意图的恢复队列", results)
        parent.Destroy()
        PollRestores()
        TestHideProbeQueue(results)
        SettingsHint()
        Assert(!WT.hintRunning && !DllCall("IsWindowVisible", "Ptr", WT.settings.Hwnd),
            "隐藏设置窗口不持续轮询悬停状态", results)
        success := true
        message := "PASS " results.Length " checks"
    } catch Error as e
        message := "FAIL " e.Message " " e.Extra "`n" e.Stack
    FileOpen(output, "w", "UTF-8").Write(message "`n" JoinResults(results))
    for file in [WT.ini,WT.journal,WT.log]
        if FileExist(file)
            FileDelete(file)
    ExitApp(success ? 0 : 1)
}

TestStartupConfirmation(results) {
    global WT
    ; 使用内存中的任务定义，不注册、删除或运行系统任务。
    service := ComObject("Schedule.Service")
    service.Connect()
    sid := StartupSID()
    def := StartupDefinition(service, sid, A_ScriptFullPath)
    task := {Name:StartupName(sid), Enabled:true, Definition:def, LastTaskResult:0}
    folder := {GetTasks:(self, flags) => [task]}
    readTask := () => folder
    VerifyStartupRegistration(task, A_ScriptFullPath)
    WT.activeIssues["startup"] := "模拟失败", WT.startupGoal := true
    WT.activeIssues["other"] := "其他问题", WT.lastError := "历史错误"
    def.Principal.RunLevel := 0
    rejected := false
    try VerifyStartupRegistration(task, A_ScriptFullPath)
    catch Error as e
        rejected := InStr(e.Message, "最高权限")
    RefreshStartup(true, readTask)
    Assert(rejected && WT.startupBaseline && !StartupConfirmed(true)
        && WT.activeIssues.Has("startup"), "已启用但权限异常不算成功", results)
    WT.startupRetry := true
    RefreshStartup(false, readTask)
    Assert(HasUnsavedSettings() && WT.configButtons[4].Enabled, "开关相同但配置异常仍可重试", results)
    Assert(ConfirmLeaveSettings("Discard") && !HasUnsavedSettings() && WT.startupRetry = -1,
        "放弃未确认的自启修改后不再重试", results)
    WT.startupRetry := true
    def.Principal.RunLevel := 1
    def.Settings.MultipleInstances := 0
    Assert(InStr(StartupIssues(def, A_ScriptFullPath), "重复启动"), "识别多实例策略异常", results)
    def.Settings.MultipleInstances := 2
    def.Triggers.Create(9)
    Assert(InStr(StartupIssues(def, A_ScriptFullPath), "仅有一个"), "识别多余的触发器", results)
    def.Triggers.Remove(2)
    RefreshStartup(false, UnavailableTaskFolder)
    Assert(!StartupConfirmed(true) && WT.activeIssues.Has("startup"), "读取失败保留自启告警", results)
    task.Enabled := false
    RefreshStartup(false, readTask)
    Assert(!StartupConfirmed(false) && WT.activeIssues.Has("startup") && WT.startupEnable.Value,
        "仅停用不算删除或启用，保留待重试的选择", results)
    task.Enabled := true
    RefreshStartup(true, readTask)
    Assert(StartupConfirmed(true) && !HasUnsavedSettings() && WT.startupRetry = -1
        && !WT.activeIssues.Has("startup") && WT.activeIssues.Has("other")
        && WT.lastError = "历史错误", "外部修复只清除已解决的自启告警", results)
    WT.activeIssues.Delete("other")
    WT.activeIssues["startup"] := "删除失败", WT.startupGoal := false
    RefreshStartup(true, readTask)
    Assert(WT.activeIssues.Has("startup"), "健康任务仍存在时保留删除失败告警", results)
    RefreshStartup(true, () => {GetTasks:(self, flags) => []})
    Assert(StartupConfirmed(false) && !WT.activeIssues.Has("startup")
        && !InStr(WT.summary.Text, "操作异常") && !InStr(BuildTrayTip(), "运行异常"),
        "确认删除后同步窗口及托盘状态", results)
    WT.lastError := ""
}

TestHideProbeQueue(results) {
    global WT
    parent := Gui(), probes := [], ids := [], now := UptimeMs()
    visible := (hwnd) => true
    blocked := (hwnd, ms) => (probes.Push({id:hwnd, ms:ms}), false)
    Loop 20 {
        hwnd := parent.AddText("Hidden", "模拟超时").Hwnd
        ids.Push(hwnd)
        DllCall("SetProp", "Ptr", hwnd, "Str", WT.prop, "Ptr", A_Index)
        WT.windows[hwnd] := {title:"模拟超时", token:A_Index, order:A_Index}
        WT.pendingHide[hwnd] := {started:now-3100-A_Index, cancel:false, activate:false}
    }
    SaveJournal()
    WT.pendingRestore[42] := {started:now, activate:false}
    fair := true
    Loop ids.Length {
        CollectRestores(visible, blocked)
        fair := fair && probes.Length = A_Index && probes[-1].ms = 5
            && probes[-1].id = ids[ids.Length+1-A_Index]
    }
    Assert(fair, "20 项超时按到期顺序每轮只探测一次", results)
    Assert(!WT.pendingRestore.Has(42) && WT.pendingHide.Count = 20
        && InStr(FileRead(WT.journal), ids[1] "|"), "批量超时仍清理失效项并保留等待记录", results)
    for id in ids {
        fair := fair && WT.pendingHide[id].nextProbe >= now + 500
        WT.pendingHide[id].nextProbe := UptimeMs() + 5000
    }
    CollectRestores(visible, blocked)
    Assert(fair && probes.Length = 20, "未到重试时间不重复探测", results)
    parent.Destroy()
    PollRestores()
    Assert(!WT.pendingHide.Count && !WT.windows.Count, "超时目标关闭后清理队列", results)
}

UnavailableTaskFolder() {
    throw Error("模拟无法读取计划任务")
}

StallTestWindow(hwnd, ready) {
    if FileExist(ready)
        FileDelete(ready)
    PostMessage(0x8001, 0, 0,, "ahk_id " hwnd)
    Loop 100 {
        if FileExist(ready)
            return
        Sleep(10)
    }
    throw Error("测试窗口未进入无响应状态")
}

HideAndWait(hwnd) {
    global WT
    if !HideWindow(hwnd, false)
        return false
    deadline := UptimeMs() + 1500
    while WT.pendingHide.Has(hwnd) && UptimeMs() < deadline {
        Sleep(10)
        PollRestores()
    }
    return WT.windows.Has(hwnd) && !DllCall("IsWindowVisible", "Ptr", hwnd)
}

PhysicalGeometry(hwnd) {
    previous := DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
    try {
        WinGetPos(&x, &y, &w, &h, "ahk_id " hwnd)
        return {x: x, y: y, w: w, h: h}
    } finally {
        DllCall("SetThreadDpiAwarenessContext", "Ptr", previous, "Ptr")
    }
}

PlaceFixtureOnMonitor(hwnd, index) {
    previous := DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
    try {
        MonitorGetWorkArea(index, &l, &t, &r, &b)
        WinGetPos(, , &w, &h, "ahk_id " hwnd)
        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0,
            "Int", l + Max(0, (r - l - w) // 2), "Int", t + Max(0, (b - t - h) // 2),
            "Int", 0, "Int", 0, "UInt", 0x15)
        Sleep(100)
    } finally {
        DllCall("SetThreadDpiAwarenessContext", "Ptr", previous, "Ptr")
    }
}

ManagerColumnsFit() {
    global WT
    rect := Buffer(16), total := 0
    DllCall("GetClientRect", "Ptr", WT.list.Hwnd, "Ptr", rect)
    Loop 4
        total += SendMessage(0x101D, A_Index - 1, 0, WT.list.Hwnd)
    return total = NumGet(rect, 8, "Int")
}

WaitForRestores() {
    global WT
    deadline := UptimeMs() + 4000
    while (WT.pendingRestore.Count || WT.pendingHide.Count) && UptimeMs() < deadline {
        Sleep(20)
        PollRestores()
    }
}

TestKeys() {
    keys := []
    Loop Actions().Length
        keys.Push("^!+F" A_Index)
    return keys
}

ControlsFor(keys) {
    controls := []
    for key in keys
        controls.Push({key: key, enabled: {Value: key != ""}})
    return controls
}

Throws(callback) {
    try callback.Call()
    catch Error
        return true
    return false
}

Assert(condition, label, results) {
    if !condition
        throw Error(label)
    results.Push(label)
}

JoinResults(results) {
    content := ""
    for result in results
        content .= "  " result "`n"
    return content
}

PreviewTools() {
    global WT
    WT.ini := A_ScriptDir "\tests\preview.ini"
    WT.journal := A_ScriptDir "\tests\preview.hidden"
    WT.log := A_ScriptDir "\tests\preview.log"
    WT.prop := "Kirara.WindowTool.Hidden.Test.v1"
    keys := TestKeys()
    for i, action in Actions()
        IniWrite(keys[i], WT.ini, "Hotkeys", action.name)
    InitManager()
    ShowManager()
    SetTimer((*) => ExitApp(), -180000)
    Persistent()
}

RunCrashHost(hwnd) {
    global WT
    WT.journal := A_ScriptDir "\tests\crash.hidden"
    WT.log := A_ScriptDir "\tests\crash.log"
    WT.prop := "Kirara.WindowTool.Hidden.Test.v1"
    DetectHiddenWindows(true)
    if !HideAndWait(hwnd)
        ExitApp(1)
    FileOpen(A_ScriptDir "\tests\crash.ready", "w", "UTF-8").Write("ready")
    SetTimer((*) => ExitApp(), -60000)
    Persistent()
}
