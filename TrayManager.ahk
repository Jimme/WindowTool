; SPDX-License-Identifier: GPL-2.0-or-later
; Copyright (C) 2026 JimmeYoumu
; 托盘与窗口管理。保留原有窗口定位逻辑。
global WT := {version: "0.3.2", windows: Map(), keys: [], configuredKeys: [], keyErrors: Map(), bindings: Map(), nextKeyId: 8192,
    winF11Hook: false, pendingHide: Map(), startupChecked: -1, startupBaseline: false,
    startupPresent: false, startupGoal: -1, startupRetry: -1,
    startupWarning: true, startupLabel: "未检测", startupDetails: "尚未检测登录启动。",
    resetWidths: false, manualWidths: "", failedKey: 0, hintRunning: false,
    gui: 0, list: 0, settings: 0, recorder: 0, warnings: "", summary: 0, snapshot: "",
    recoveryBlocked: false, lastError: "", activeIssues: Map(), hooksPaused: false, pendingRestore: Map(),
    showProcess: true, showTime: true, icons: Map(), imageList: 0, trayReady: false,
    ini: A_ScriptDir "\WindowTool.ini", journal: A_ScriptDir "\WindowTool.hidden",
    log: A_ScriptDir "\WindowTool.log", prop: "Kirara.WindowTool.Hidden.v1",
    title: "Kirara.WindowTool.Manager.v1", mutex: 0, retry: 0, serial: 0}
#Include Hotkeys.ahk
#Include Startup.ahk
#Include Settings.ahk
#Include Updates.ahk

UptimeMs() => DllCall("GetTickCount64", "Int64")

AppIconPath() => A_IsCompiled ? A_ScriptFullPath : A_ScriptDir "\assets\WindowTool.ico"

InitManager() {
    global WT, WT_TEST
    if !A_IsCompiled
        try TraySetIcon(AppIconPath())
    namespace := WT_TEST ? "Kirara.WindowTool.Test.v1" : "Kirara.WindowTool.v1"
    WT.title := namespace ".Manager"
    ; 二次启动只打开已有实例的管理界面，不替换持有隐藏窗口的实例。
    WT.openMsg := DllCall("RegisterWindowMessage", "Str", namespace ".Open", "UInt")
    DetectHiddenWindows(true)
    SetTitleMatchMode(3)
    ; 先走窗口消息，普通权限的第二次启动无需打开管理员实例的互斥体。
    if OpenExistingManager()
        ExitApp()
    WT.mutex := DllCall("CreateMutex", "Ptr", 0, "Int", false,
        "Str", "Local\" namespace, "Ptr")
    alreadyRunning := A_LastError = 183
    if !WT.mutex || alreadyRunning {
        Loop 30 {
            if OpenExistingManager()
                ExitApp()
            Sleep(100)
        }
        MsgBox("已有 WindowTool 实例，但暂时无法连接。请稍后再次打开。", "WindowTool")
        ExitApp()
    }
    DetectHiddenWindows(true)
    WinSetTitle(WT.title, "ahk_id " A_ScriptHwnd)
    WT.taskbarMsg := DllCall("RegisterWindowMessage", "Str", "TaskbarCreated", "UInt")
    ; 仅允许两个无参数通知通过 UIPI：任务栏重建、打开管理界面。
    for msg in [WT.openMsg, WT.taskbarMsg] {
        if !DllCall("ChangeWindowMessageFilterEx", "Ptr", A_ScriptHwnd,
            "UInt", msg, "UInt", 1, "Ptr", 0)
            WTLog("消息过滤设置失败: " msg " error=" A_LastError)
    }
    OnMessage(WT.openMsg, (*) => ShowManager())
    OnMessage(WT.taskbarMsg, TaskbarRecreated)
    OnMessage(0x312, HandleHotkey)
    OnExit(ManagerExit)
    try RecoverWindows()
    catch Error as e {
        WT.warnings .= "恢复记录读取失败：" e.Message "`n"
        WT.recoveryBlocked := true
        WTLog(WT.warnings)
    }
    try {
        WT.winF11Hook := IniRead(WT.ini, "Hotkeys", "WinF11Compatibility", "0") = "1"
        StartKeys()
    }
    catch Error as e {
        WT.warnings .= "配置读取失败：" e.Message "`n"
        WT.winF11Hook := false
        StartKeys(DefaultKeys())
    }
    A_TrayMenu.Delete()
    A_TrayMenu.Add("窗口管理…", (*) => ShowManager())
    A_TrayMenu.Default := "窗口管理…"
    A_TrayMenu.Add("恢复最近收起的窗口", (*) => RestoreLatest())
    A_TrayMenu.Add("恢复全部窗口", (*) => RestoreAll())
    A_TrayMenu.Add()
    A_TrayMenu.Add("设置…", ShowSettings)
    A_TrayMenu.Add()
    A_TrayMenu.Add("退出（恢复全部窗口）", (*) => ExitApp())
    WT.trayReady := true
    UpdateTrayTip()
    UpdateTrayActions()
    try {
        WT.showProcess := IniRead(WT.ini, "Interface", "ShowProcess", 1) = 1
        WT.showTime := IniRead(WT.ini, "Interface", "ShowTime", 1) = 1
    }
    StartTrayRecovery()
    ; 图标检查只在图标缺失时重建，不周期性闪烁已有图标。
    SetTimer(EnsureTray, 30000)
    SetTimer(MaintainWindows, 2000)
    WTLog("启动 AHK=" A_AhkVersion " admin=" A_IsAdmin " pid=" DllCall("GetCurrentProcessId"))
    if WT.warnings != "" || WT.keyErrors.Count
        ShowManager()
}

OpenExistingManager() {
    global WT
    if hwnd := WinExist(WT.title " ahk_class AutoHotkey")
        return DllCall("PostMessage", "Ptr", hwnd, "UInt", WT.openMsg, "Ptr", 0, "Ptr", 0)
    return false
}

WTLog(message) {
    global WT
    try {
        if FileExist(WT.log) && FileGetSize(WT.log) > 524288
            FileMove(WT.log, WT.log ".old", true)
        FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") " " message "`n", WT.log, "UTF-8")
    }
}

TaskbarRecreated(*) {
    WTLog("收到 TaskbarCreated")
    StartTrayRecovery()
    ; 不返回非空值，让 AHK 自带的消息处理继续执行。
}

StartTrayRecovery() {
    global WT
    WT.retry := 0
    EnsureTray()
    SetTimer(RetryTray, 2000)
}

RetryTray() {
    global WT
    if EnsureTray() {
        SetTimer(RetryTray, 0)
        return
    }
    WT.retry += 1
    if WT.retry >= 15
        SetTimer(RetryTray, 0)
}

TrayExists() {
    ; 默认 AHK 托盘图标 ID=1028 (AHK_NOTIFYICON)，结构大小兼容 x86/x64。
    ident := Buffer(A_PtrSize = 8 ? 40 : 28, 0)
    NumPut("UInt", ident.Size, ident)
    NumPut("Ptr", A_ScriptHwnd, ident, A_PtrSize = 8 ? 8 : 4)
    NumPut("UInt", 1028, ident, A_PtrSize = 8 ? 16 : 8)
    rect := Buffer(16, 0)
    return DllCall("Shell32\Shell_NotifyIconGetRect", "Ptr", ident, "Ptr", rect, "Int") = 0
}

EnsureTray() {
    if TrayExists()
        return true
    ; 切换可清除 AHK 初次 NIM_ADD 失败后留下的内部状态。
    UpdateTrayTip()
    A_IconHidden := true
    A_IconHidden := false
    ok := TrayExists()
    WTLog("托盘重建 " (ok ? "成功" : "失败，等待重试"))
    return ok
}

WindowMatches(hwnd, record) {
    global WT
    return DllCall("IsWindow", "Ptr", hwnd) &&
        DllCall("GetProp", "Ptr", hwnd, "Str", WT.prop, "Ptr") = record.token
}

SaveJournal() {
    global WT
    if WT.recoveryBlocked
        throw Error("恢复记录尚未成功读取，为保护原记录，暂不允许收起新窗口。")
    content := ""
    for hwnd, record in WT.windows
        content .= hwnd "|" record.token "`n"
    ; 原子替换；写入失败时不隐藏新的窗口。
    file := FileOpen(WT.journal ".tmp", "w", "UTF-8")
    if !file
        throw Error("无法写入隐藏窗口恢复记录。")
    try {
        if file.Write(content) != StrLen(content) || !DllCall("FlushFileBuffers", "Ptr", file.Handle)
            throw Error("隐藏窗口恢复记录未能完整写入。")
    } finally {
        file.Close()
    }
    FileMove(WT.journal ".tmp", WT.journal, true)
}

RecoverWindows() {
    global WT
    if !FileExist(WT.journal)
        return
    damaged := false
    Loop Parse FileRead(WT.journal, "UTF-8"), "`n", "`r" {
        if Trim(A_LoopField) = ""
            continue
        if !RegExMatch(A_LoopField, "^([1-9][0-9]{0,9})\|([1-9][0-9]{0,9})\z", &fields)
            || Integer(fields[1]) > 0xFFFFFFFF || Integer(fields[2]) > 0x7FFFFFFF {
            damaged := true
            continue
        }
        hwnd := Integer(fields[1]), record := {token: Integer(fields[2]), title: "上次收起的窗口", order: ++WT.serial}
        if WindowMatches(hwnd, record)
            WT.windows[hwnd] := record
    }
    if damaged
        WT.recoveryBlocked := true
    RestoreAll(false)
    if damaged
        throw Error("恢复记录部分损坏，已尝试恢复有效窗口。请保留原文件并检查。")
}

IsWindowShown(hwnd) => DllCall("IsWindowVisible", "Ptr", hwnd)

WindowResponsive(hwnd, timeout := 50) {
    return DllCall("SendMessageTimeoutW", "Ptr", hwnd, "UInt", 0, "Ptr", 0, "Ptr", 0,
        "UInt", 0x23, "UInt", timeout, "Ptr", 0)
}

HideWindow(hwnd, notify := true) {
    global WT
    previousCritical := A_IsCritical
    Critical("On")
    try {
        if !hwnd || hwnd = A_ScriptHwnd || WT.windows.Has(hwnd)
            return false
        if WT.recoveryBlocked
            throw Error("恢复记录读取失败，暂不允许收起新窗口。请保留恢复记录并检查日志。")
        target := "ahk_id " hwnd
        if WinGetPID(target) = DllCall("GetCurrentProcessId")
            return false
        className := WinGetClass(target)
        if className = "Progman" || className = "WorkerW" || InStr(className, "Shell_") = 1
            return false
        if !DllCall("IsWindowVisible", "Ptr", hwnd)
            || DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") != hwnd
            return false
        if !WindowResponsive(hwnd) {
            if notify
                TrayTip("窗口未响应，未收起。请稍后重试。", "WindowTool")
            return false
        }
        ; 新窗口属性会随窗口销毁自动消失，避免句柄重用后误恢复其他窗口。
        record := {title: WinGetTitle(target), token: Random(1, 0x7FFFFFFF), order: ++WT.serial,
            time: FormatTime(, "HH:mm:ss"), process: "", path: ""}
        try record.process := WinGetProcessName(target)
        try record.path := WinGetProcessPath(target)
        if !DllCall("SetProp", "Ptr", hwnd, "Str", WT.prop, "Ptr", record.token)
            throw Error("无法操作这个窗口，请确认 WindowTool 与目标程序的权限。")
        WT.windows[hwnd] := record
        try SaveJournal()
        catch Error as e {
            WT.windows.Delete(hwnd)
            DllCall("RemoveProp", "Ptr", hwnd, "Str", WT.prop, "Ptr")
            throw e
        }
        if !WindowMatches(hwnd, record) || !DllCall("ShowWindowAsync", "Ptr", hwnd, "Int", 0) {
            FinishRestore(hwnd)
            FlushRestores()
            throw Error("无法提交收起请求。")
        }
        if DllCall("IsWindowVisible", "Ptr", hwnd) {
            WT.pendingHide[hwnd] := {started: UptimeMs(), cancel: false, activate: false}
            SetTimer(PollRestores, 50)
        }
        if WT.activeIssues.Has("hide")
            WT.activeIssues.Delete("hide")
        RefreshManager()
        return true
    } catch Error as e {
        WT.lastError := e.Message
        WT.activeIssues["hide"] := e.Message
        UpdateSummary()
        WTLog("收起失败: " e.Message)
        if notify
            MsgBox(e.Message, "WindowTool")
        return false
    } finally {
        Critical(previousCritical)
    }
}

RestoreWindow(hwnd, activate := true, batch := false) {
    global WT
    if !WT.windows.Has(hwnd)
        return false
    record := WT.windows[hwnd]
    matches := WindowMatches(hwnd, record)
    ; 失效句柄也交由同一轮轮询清理，不向身份不匹配的窗口发送显示请求。
    if WT.pendingRestore.Has(hwnd)
        return true
    ; 不能把尚未处理隐藏请求的可见窗口误判为恢复成功。
    if WT.pendingHide.Has(hwnd) {
        request := WT.pendingHide[hwnd]
        request.cancel := true
        request.activate := request.activate || activate
        if !batch
            UpdateQueueStatus()
        return true
    }
    ; 不等待其他进程处理显示消息，目标无响应时主界面仍可操作。
    mode := activate ? (DllCall("IsIconic", "Ptr", hwnd) ? 9 : 5) : 8
    if matches && !DllCall("ShowWindowAsync", "Ptr", hwnd, "Int", mode) {
        WT.lastError := "无法发送恢复请求；窗口记录已保留，可稍后重试。"
        WT.activeIssues["restore:" hwnd] := WT.lastError
        UpdateSummary()
        return false
    }
    WT.pendingRestore[hwnd] := {started: UptimeMs(), activate: activate}
    if !batch
        BeginRestorePolling()
    return true
}

FinishRestore(hwnd) {
    global WT
    if WT.pendingHide.Has(hwnd)
        WT.pendingHide.Delete(hwnd)
    if WT.activeIssues.Has("restore:" hwnd)
        WT.activeIssues.Delete("restore:" hwnd)
    if WT.windows.Has(hwnd) {
        if WindowMatches(hwnd, WT.windows[hwnd])
            DllCall("RemoveProp", "Ptr", hwnd, "Str", WT.prop, "Ptr")
        WT.windows.Delete(hwnd)
    }
    if WT.pendingRestore.Has(hwnd)
        WT.pendingRestore.Delete(hwnd)
}

BeginRestorePolling() {
    global WT
    if WT.pendingRestore.Count || WT.pendingHide.Count {
        SetTimer(PollRestores, 50)
        PollRestores()
        if WT.pendingRestore.Count || WT.pendingHide.Count
            UpdateQueueStatus()
    }
}

UpdateQueueStatus() {
    global WT
    UpdateSummary()
    UpdateManagerButtons()
    UpdateTrayActions()
    if WT.settings && WT.tabs.Value = 4 && DllCall("IsWindowVisible", "Ptr", WT.settings.Hwnd)
        RefreshDiagnostics()
}

FlushRestores() {
    global WT
    if !WT.recoveryBlocked {
        try SaveJournal()
        catch Error as e
            WTLog("更新恢复记录失败: " e.Message)
    }
    RefreshManager()
}

PollRestores() {
    previous := A_IsCritical
    Critical("On")
    try CollectRestores()
    finally Critical(previous)
}

CollectRestores(isVisible := IsWindowShown, probe := WindowResponsive) {
    global WT
    done := [], timeout := []
    changed := false, due := 0, now := UptimeMs(), firstTimeout := false
    for hwnd, request in WT.pendingHide.Clone() {
        if !WT.windows.Has(hwnd) || !WindowMatches(hwnd, WT.windows[hwnd]) {
            done.Push(hwnd)
            continue
        }
        if !isVisible.Call(hwnd) {
            WT.pendingHide.Delete(hwnd)
            changed := true
            if request.cancel || now - request.started >= 3000
                RestoreWindow(hwnd, request.activate, true)
        } else if now - request.started >= 3000 {
            ; 隐藏请求无法撤销。只在目标重新响应后补发显示请求，先保留令牌与磁盘记录。
            if !HasProp(request, "nextProbe") {
                request.cancel := true
                request.nextProbe := request.started + 3000
                firstTimeout := true
                changed := true
            }
            ; 每轮只等一个窗口，按到期时间选取，避免队尾长期得不到检查。
            if now >= request.nextProbe && (!due || request.nextProbe < WT.pendingHide[due].nextProbe)
                due := hwnd
        }
    }
    if firstTimeout {
        WT.lastError := "收起超时，正在确认窗口状态。"
        WTLog(WT.lastError)
    }
    if due {
        request := WT.pendingHide[due]
        request.nextProbe := UptimeMs() + 500
        if probe.Call(due, 5) && WindowMatches(due, WT.windows[due])
            && DllCall("ShowWindowAsync", "Ptr", due, "Int", 8) {
            WT.pendingHide.Delete(due)
            WT.pendingRestore[due] := {started: UptimeMs(), activate: request.activate, checkAgain: true}
            changed := true
        }
    }
    for hwnd, request in WT.pendingRestore {
        if !WT.windows.Has(hwnd) || !WindowMatches(hwnd, WT.windows[hwnd])
            done.Push(hwnd)
        else if HasProp(request, "checkAgain") && UptimeMs() - request.started < 100
            continue
        else if DllCall("IsWindowVisible", "Ptr", hwnd) {
            if request.activate
                DllCall("SetForegroundWindow", "Ptr", hwnd)
            done.Push(hwnd)
        } else if UptimeMs() - request.started >= 3000
            timeout.Push(hwnd)
    }
    for hwnd in done
        FinishRestore(hwnd)
    for hwnd in timeout {
        WT.pendingRestore.Delete(hwnd)
        WT.lastError := "窗口恢复超时，可能未响应；恢复记录已保留，可再次尝试。"
        WT.activeIssues["restore:" hwnd] := WT.lastError
        WTLog(WT.lastError)
    }
    if done.Length
        FlushRestores()
    else if timeout.Length || changed
        UpdateQueueStatus()
    if !WT.pendingRestore.Count && !WT.pendingHide.Count
        SetTimer(PollRestores, 0)
}

; “恢复最近”允许提前撤销正在收起的窗口，但不能重复排队。
CanRequestLatest(hwnd) {
    global WT
    return !WT.pendingRestore.Has(hwnd) && (!WT.pendingHide.Has(hwnd) || !WT.pendingHide[hwnd].cancel)
}

RestoreLatest() {
    global WT
    stale := [], latest := 0, order := -1
    for hwnd, record in WT.windows {
        if !WindowMatches(hwnd, record)
            stale.Push(hwnd)
        else if CanRequestLatest(hwnd) && record.order > order
            latest := hwnd, order := record.order
    }
    for hwnd in stale
        RestoreWindow(hwnd, false)
    if latest
        RestoreWindow(latest)
}

RestoreAll(activate := false) {
    global WT
    handles := []
    for hwnd in WT.windows
        handles.Push(hwnd)
    for hwnd in handles
        RestoreWindow(hwnd, activate, true)
    BeginRestorePolling()
}

ShowManager(*) {
    OpenSettings(0)
}

CreateManagerPage(g) {
    global WT
    WT.gui := g
    WT.list := g.AddListView("x17 y46 w494 h208 -Multi +0x04000000", ["窗口标题", "窗口句柄", "所属程序", "收起时间"])
    WT.listLayout := ""
    WT.imageList := IL_Create(16)
    WT.list.SetImageList(WT.imageList, 1)
    WT.icons := Map()
    WT.list.ModifyCol(2, 0)
    ApplyListPreferences()
    g.SetFont("s9 w600", "Microsoft YaHei UI")
    WT.managerEmptyTitle := g.AddText("x31 y134 w466 h22 Center +0x200 Hidden", "没有已收起的窗口")
    g.SetFont("s9 w400", "Microsoft YaHei UI")
    WT.managerEmptyDetail := g.AddText("x31 y156 w466 h22 Center +0x200 Hidden", "")
    for ctrl in [WT.managerEmptyTitle, WT.managerEmptyDetail]
        DllCall("SetWindowPos", "Ptr", ctrl.Hwnd, "Ptr", 0, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
    InitManagerAppearance()
    WT.list.OnEvent("DoubleClick", (control, row) => row ? RestoreSelected() : 0)
    WT.list.OnEvent("ItemSelect", (*) => UpdateManagerButtons())
    WT.restoreSelectedButton := g.AddButton("x17 y262 w82 h25", "恢复选中")
    WT.restoreSelectedButton.OnEvent("Click", (*) => RestoreSelected())
    WT.restoreAllButton := g.AddButton("x105 y262 w82 h25", "恢复全部")
    WT.restoreAllButton.OnEvent("Click", (*) => RestoreAll())
    WT.summary := g.AddText("x196 y262 w239 h25 +0x4200", "")
    WT.managerHints := Map(WT.list.Hwnd, "list", WT.restoreSelectedButton.Hwnd, "selected", WT.restoreAllButton.Hwnd, "all")
    WT.hoverControl := 0, WT.hoverSince := 0
}

RefreshManager() {
    global WT
    UpdateTrayActions()
    UpdateSummary()
    if !WT.list
        return
    if WT.tabs.Value = 4 && DllCall("IsWindowVisible", "Ptr", WT.settings.Hwnd)
        RefreshDiagnostics()
    UpdateManagerButtons()
    snapshot := ""
    for hwnd, record in WT.windows
        snapshot .= hwnd "|" record.title "`n"
    if snapshot == WT.snapshot
        return
    WT.snapshot := snapshot
    top := SendMessage(0x1027, 0, 0, WT.list.Hwnd) + 1
    topHwnd := top <= WT.list.GetCount() ? WT.list.GetText(top, 2) : ""
    row := WT.list.GetCount()
    while row > 0 {
        if !WT.windows.Has(Integer(WT.list.GetText(row, 2)))
            WT.list.Delete(row)
        row--
    }
    ; 仅在列表已清空时回收，避免改变现有行的图标索引。
    if !WT.windows.Count && WT.icons.Count > 64
        && DllCall("comctl32\ImageList_Remove", "Ptr", WT.imageList, "Int", -1)
        WT.icons.Clear()
    rows := Map()
    Loop WT.list.GetCount()
        rows[Integer(WT.list.GetText(A_Index, 2))] := A_Index
    for hwnd, record in WT.windows {
        title := record.title = "" ? "（无标题窗口）" : record.title
        process := HasProp(record, "process") ? record.process : "未知"
        time := HasProp(record, "time") ? record.time : "上次运行"
        if rows.Has(hwnd) {
            row := rows[hwnd]
            if !(WT.list.GetText(row, 1) == title) || WT.list.GetText(row, 3) != process || WT.list.GetText(row, 4) != time
                WT.list.Modify(row, "", title, hwnd, process, time)
            continue
        }
        icon := 0
        if HasProp(record, "path") && record.path != "" {
            if !WT.icons.Has(record.path) {
                try WT.icons[record.path] := IL_Add(WT.imageList, record.path)
                catch
                    WT.icons[record.path] := 0
            }
            icon := WT.icons[record.path]
        }
        rows[hwnd] := WT.list.Add(icon ? "Icon" icon : "", title, hwnd, process, time)
    }
    FitManagerColumns()
    if topHwnd != "" && rows.Has(Integer(topHwnd)) {
        delta := rows[Integer(topHwnd)] - 1 - SendMessage(0x1027, 0, 0, WT.list.Hwnd)
        rect := Buffer(16, 0)
        if delta && SendMessage(0x100E, 0, rect.Ptr, WT.list.Hwnd)
            SendMessage(0x1014, 0, delta * (NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int")), WT.list.Hwnd)
    }
    UpdateManagerButtons()
}

CanRestore(hwnd) {
    global WT
    return WT.windows.Has(hwnd) && !WT.pendingRestore.Has(hwnd) && !WT.pendingHide.Has(hwnd)
}

HasRestorableWindows() {
    global WT
    return WT.windows.Count > WT.pendingRestore.Count + WT.pendingHide.Count
}

UpdateManagerButtons() {
    global WT
    if !HasProp(WT, "restoreSelectedButton")
        return
    row := WT.list.GetNext()
    WT.restoreSelectedButton.Enabled := row && CanRestore(Integer(WT.list.GetText(row, 2)))
    WT.restoreAllButton.Enabled := HasRestorableWindows()
}

RestoreSelected() {
    global WT
    if (row := WT.list.GetNext()) && CanRestore(Integer(WT.list.GetText(row, 2))) {
        if !RestoreWindow(Integer(WT.list.GetText(row, 2)))
            MsgBox("窗口暂时无法恢复，请确认目标程序与 WindowTool 的运行权限，并保留恢复记录。", "WindowTool")
    }
}

SettingsMouseMove(wp, lp, msg, hwnd) {
    global WT
    if WT.settings && !WT.hoverControl && !WT.hintRunning
        && (hwnd = WT.settings.Hwnd || DllCall("IsChild", "Ptr", WT.settings.Hwnd, "Ptr", hwnd)) {
        WT.hintRunning := true
        SetTimer(SettingsHint, 60)
    }
}

SettingsHint() {
    global WT
    if !DllCall("IsWindowVisible", "Ptr", WT.settings.Hwnd) {
        SetTimer(SettingsHint, 0)
        WT.hintRunning := false
        return
    }
    RevealSettingsFocus()
    MouseGetPos(, , &window, &control, 2)
    if window != WT.settings.Hwnd {
        UpdateSettingsHover(0)
        if !HasProp(WT, "viewport") || !WT.viewport {
            SetTimer(SettingsHint, 0)
            WT.hintRunning := false
            return
        }
        SetTimer(SettingsHint, 100)
        return
    }
    if !WT.hintRunning {
        WT.hintRunning := true
        SetTimer(SettingsHint, 60)
    }
    if control != WT.hoverControl {
        UpdateSettingsHover(control)
        return
    }
    if WT.hoverSince = 0 || UptimeMs() - WT.hoverSince < 500
        return
    text := ""
    if WT.tabs.Value = 1 && WT.managerHints.Has(control)
        text := ManagerHint(WT.managerHints[control])
    else if control = WT.keyStatus.Hwnd
        text := WT.keyStatus.Text
    else if control = WT.updateStatus.Hwnd
        text := WT.updateStatus.Text
    else if control = WT.startupInfo.Hwnd
        text := StartupHelpText()
    else if control = WT.winF11Option.Hwnd || control = WT.compatInfo.Hwnd
        text := "兼容模式可能拦截 Xbox 快捷键。键盘钩子冲突可能无法检测。"
    else if WT.keyHints.Has(control) {
        c := WT.keyHints[control]
        if control = c.display.Hwnd {
            text := c.state.Text = "录制中" ? "按带 Ctrl、Alt、Shift 或 Win 的组合键。Esc 或再次点击可取消。"
                : "点击或按空格开始录制快捷键。"
            if c.key != "" && c.state.Text != "录制中"
                text := KeyLabel(c.key) "`n" text
        } else if c.state.Text = "运行中"
            text := "快捷键已生效"
    } else if WT.tabs.Value = 4 {
        for value in WT.diagnosticValues {
            if control = value.Hwnd {
                text := value.Text
                break
            }
        }
    }
    if text != ""
        ToolTip(text)
    WT.hoverSince := 0
}

UpdateSettingsHover(control) {
    global WT
    previous := WT.hoverControl
    if control = previous
        return
    ToolTip()
    WT.hoverControl := control, WT.hoverSince := control ? UptimeMs() : 0
    for hwnd in [previous, control] {
        if WT.keyHints.Has(hwnd) && hwnd = WT.keyHints[hwnd].display.Hwnd
            InvalidateSettingsControl(hwnd)
    }
}

ManagerHint(target) {
    global WT
    switch target {
        case "list":
            return "双击恢复窗口；无响应时保留记录，可稍后重试。"
        case "selected":
            return "恢复列表中选中的窗口；也可双击该行。"
        case "all":
            return "恢复所有已收起的窗口。`n快捷键：" KeyLabel(WT.keys[7])
    }
}

UpdateSummary() {
    global WT
    UpdateTrayTip()
    if !WT.summary
        return
    key := AppliedKeyLabel(1)
    hint := WT.recoveryBlocked ? "恢复记录异常，详情见状态与诊断。"
        : key = "停用" ? "收起快捷键已停用，可到快捷键页启用。"
        : key = "不可用" ? "收起快捷键不可用，请到状态与诊断检查。"
        : "收起快捷键：" key
    if !HasProp(WT, "emptyManagerHint") || WT.emptyManagerHint != hint {
        WT.emptyManagerHint := hint
        WT.managerEmptyDetail.Text := hint
    }
    UpdateManagerEmpty()
    text := "已收起 " WT.windows.Count " 个窗口"
    status := ""
    if WT.recoveryBlocked
        status := "恢复记录异常，见诊断"
    else if WT.pendingHide.Count && WT.pendingRestore.Count
        status := "收起中 " WT.pendingHide.Count " · 恢复中 " WT.pendingRestore.Count
    else if WT.pendingHide.Count
        status := "正在确认收起 " WT.pendingHide.Count " 个"
    else if WT.pendingRestore.Count
        status := "正在恢复 " WT.pendingRestore.Count " 个"
    else if WT.activeIssues.Count || WT.warnings != ""
        status := "操作异常，见诊断"
    else if WT.keyErrors.Count
        status := WT.keyErrors.Count " 项键位不可用"
    else if WT.windows.Count
        status := "双击恢复"
    if status != ""
        text .= " · " status
    if WT.summary.Text != text
        WT.summary.Text := text
}

UpdateManagerEmpty() {
    global WT
    visible := WT.settings && WT.tabs.Value = 1 && !WT.windows.Count
    for ctrl in [WT.managerEmptyTitle, WT.managerEmptyDetail] {
        if ctrl.Visible != visible
            ctrl.Visible := visible
    }
}

AppliedKeyLabel(index) {
    global WT
    if WT.keys.Length >= index && WT.keys[index] != ""
        return StrReplace(KeyLabel(WT.keys[index]), " + ", "+")
    return WT.keyErrors.Has(index) ? "不可用" : "停用"
}

BuildTrayTip() {
    global WT
    tip := "WindowTool " WT.version "`n已收起窗口：" WT.windows.Count
    names := ["收起窗口：", "恢复窗口：", "窗口管理："]
    fallback := "见设置"
    remaining := 127 - StrLen(tip)
    for name in names
        remaining -= StrLen(name fallback) + 1
    for index, name in names {
        key := AppliedKeyLabel(index)
        extra := StrLen(key) - StrLen(fallback)
        if extra > remaining
            key := fallback
        else
            remaining -= extra
        tip .= "`n" name key
    }
    issue := WT.recoveryBlocked ? "恢复记录异常"
        : WT.activeIssues.Count || WT.warnings != "" ? "有运行异常，见诊断"
        : WT.keyErrors.Count ? WT.keyErrors.Count " 项快捷键不可用" : ""
    return issue != "" && StrLen(tip) + StrLen(issue) + 1 <= 127 ? tip "`n" issue : tip
}

UpdateTrayTip() {
    global WT
    if !WT.trayReady
        return
    tip := BuildTrayTip()
    if A_IconTip != tip
        A_IconTip := tip
}

MaintainWindows() {
    global WT
    if !WT.windows.Count
        return
    previousCritical := A_IsCritical
    Critical("On")
    try {
        stale := [], changed := false
        visible := WT.gui && WT.tabs.Value = 1 && DllCall("IsWindowVisible", "Ptr", WT.gui.Hwnd)
        for hwnd, record in WT.windows {
            if WT.pendingRestore.Has(hwnd) || WT.pendingHide.Has(hwnd)
                continue
            if !WindowMatches(hwnd, record)
                stale.Push(hwnd)
            else if DllCall("IsWindowVisible", "Ptr", hwnd) {
                DllCall("RemoveProp", "Ptr", hwnd, "Str", WT.prop, "Ptr")
                stale.Push(hwnd)
            } else if visible {
                try {
                    title := WinGetTitle("ahk_id " hwnd)
                    if !(record.title == title)
                        record.title := title, changed := true
                }
            }
        }
        for hwnd in stale
            WT.windows.Delete(hwnd)
        for hwnd in stale
            if WT.activeIssues.Has("restore:" hwnd)
                WT.activeIssues.Delete("restore:" hwnd)
        if stale.Length {
            if !WT.recoveryBlocked {
                try SaveJournal()
                catch Error as e
                    WTLog("清理恢复记录失败: " e.Message)
            }
        }
        if changed || stale.Length
            RefreshManager()
    } finally {
        Critical(previousCritical)
    }
}

ManagerExit(reason, code, decision := "") {
    global WT
    CancelRecording()
    if reason != "Shutdown" && reason != "Logoff" && reason != "Error"
        if !ConfirmLeaveSettings(decision, "退出")
            return 1
    RestoreAll()
    ; 退出仅作有界等待，绝不因目标无响应无限阻塞。
    deadline := UptimeMs() + 500
    while (WT.pendingRestore.Count || WT.pendingHide.Count) && UptimeMs() < deadline {
        Sleep(20)
        PollRestores()
    }
    ; 恢复失败时阻止普通退出，保留再次尝试的入口。
    if WT.windows.Count && reason != "Shutdown" && reason != "Logoff" {
        MsgBox("仍有窗口未能恢复，请先在管理界面恢复后再退出。", "WindowTool")
        ShowManager()
        return 1
    }
    SaveManagerWidths()
    UnregisterKeys()
    if WT.mutex {
        DllCall("CloseHandle", "Ptr", WT.mutex)
        WT.mutex := 0
    }
}

UpdateTrayActions() {
    global WT
    if !WT.trayReady
        return
    ready := HasRestorableWindows()
    latest := ready
    if !latest {
        for hwnd in WT.pendingHide {
            if CanRequestLatest(hwnd) {
                latest := true
                break
            }
        }
    }
    for label in ["恢复最近收起的窗口", "恢复全部窗口"] {
        if A_Index = 1 ? latest : ready
            A_TrayMenu.Enable(label)
        else
            A_TrayMenu.Disable(label)
    }
}

; 仅持久化手调的三列。逻辑像素与列显隐一起校验，避免沿用不匹配的布局。
ReadManagerWidths(value, showProcess, showTime) {
    if !RegExMatch(value, "^(\d{1,4}),(\d{1,4}),(\d{1,4})$", &m)
        return false
    widths := [Integer(m[1]), Integer(m[2]), Integer(m[3])]
    for i, shown in [true, showProcess, showTime]
        if shown ? (widths[i] < 16 || widths[i] > 2048) : widths[i] != 0
            return false
    return widths
}

SaveManagerWidths() {
    global WT
    if !WT.list || !HasProp(WT, "autoWidths")
        return
    widths := [], hwnd := WT.list.Hwnd
    for col in [0, 2, 3]
        widths.Push(SendMessage(0x101D, col, 0, hwnd))
    if WT.manualWidths = "" && WT.autoWidths = (widths[1] "|" widths[2] "|" widths[3])
        return
    value := Round(widths[1]*96/A_ScreenDPI) "," Round(widths[2]*96/A_ScreenDPI) "," Round(widths[3]*96/A_ScreenDPI)
    if value = WT.manualWidths || !ReadManagerWidths(value, WT.showProcess, WT.showTime)
        return
    previous := A_IsCritical
    Critical("On")
    try {
        temp := WT.ini ".width.tmp"
        if FileExist(WT.ini)
            FileCopy(WT.ini, temp, true)
        else if FileExist(temp)
            FileDelete(temp)
        IniWrite(value, temp, "Interface", "ColumnWidths")
        FileMove(temp, WT.ini, true)
        WT.manualWidths := value
    } catch Error as e
        WTLog("保存列宽失败：" e.Message)
    finally Critical(previous)
}

ApplyListPreferences() {
    global WT
    if WT.list {
        layout := WT.showProcess ":" WT.showTime
        if WT.listLayout = layout
            return
        initial := WT.listLayout = ""
        WT.listLayout := layout
        WT.list.ModifyCol(3, WT.showProcess ? 137 : 0)
        WT.list.ModifyCol(4, WT.showTime ? 76 : 0)
        FitManagerColumns(true)
        WT.manualWidths := ""
        if initial {
            try {
                value := IniRead(WT.ini, "Interface", "ColumnWidths", "")
                if widths := ReadManagerWidths(value, WT.showProcess, WT.showTime) {
                    for i, col in [0, 2, 3]
                        SendMessage(0x101E, col, SettingsScale(widths[i]), WT.list.Hwnd)
                    WT.manualWidths := value
                }
            }
        }
    }
}

FitManagerColumns(reset := false) {
    global WT
    ; 客户区已经扣除实际滚动条。直接使用物理像素，避免分数 DPI 下重复取整。
    hwnd := WT.list.Hwnd
    title := SendMessage(0x101D, 0, 0, hwnd)
    process := SendMessage(0x101D, 2, 0, hwnd)
    time := SendMessage(0x101D, 3, 0, hwnd)
    ; 任意一列被拖动后，后续刷新不再覆盖用户布局。
    if !reset && (WT.manualWidths != "" || WT.autoWidths != (title "|" process "|" time))
        return
    rect := Buffer(16)
    DllCall("GetClientRect", "Ptr", hwnd, "Ptr", rect)
    target := Max(SettingsScale(100), NumGet(rect, 8, "Int") - process - time)
    if title != target
        SendMessage(0x101E, 0, target, hwnd)
    WT.autoWidths := target "|" process "|" time
}

#Include tests\SelfTest.ahk
