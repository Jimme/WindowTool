; SPDX-License-Identifier: GPL-2.0-or-later
; Copyright (C) 2026 JimmeYoumu
; 所有用户操作共用一份定义，供配置、托盘和设置界面使用。
Actions() {
    return [
        {name: "Hide", label: "收起当前窗口", key: "^+CapsLock"},
        {name: "Restore", label: "恢复最近窗口", key: "^!CapsLock"},
        {name: "Manager", label: "打开管理界面", key: "#F9"},
        {name: "Center", label: "窗口居中", key: "#F12"},
        {name: "Vertical", label: "窗口上 / 中 / 下", key: "#F11"},
        {name: "Horizontal", label: "窗口左 / 中 / 右", key: "#F10"},
        {name: "RestoreAll", label: "恢复全部窗口", key: ""},
        {name: "Settings", label: "打开设置", key: ""},
        {name: "RepairTray", label: "修复托盘图标", key: ""},
        {name: "Exit", label: "退出并恢复窗口", key: ""}]
}

DefaultKeys() {
    keys := []
    for action in Actions()
        keys.Push(action.key)
    return keys
}

LoadKeys() {
    global WT
    keys := []
    for action in Actions()
        keys.Push(IniRead(WT.ini, "Hotkeys", action.name, action.key))
    return keys
}

ParseKey(key) {
    key := Trim(key)
    modifiers := 0
    while StrLen(key) && InStr("^!+#", SubStr(key, 1, 1)) {
        ch := SubStr(key, 1, 1)
        modifiers |= ch = "^" ? 2 : ch = "!" ? 1 : ch = "+" ? 4 : 8
        key := SubStr(key, 2)
    }
    vk := GetKeyVK(key)
    if !modifiers || !vk || InStr(key, " ") || IsModifier(vk)
        throw ValueError("请录制带 Ctrl / Alt / Shift / Win 的组合键。")
    canonical := KeyFromVK(modifiers, vk)
    return {modifiers: modifiers, vk: vk, key: canonical, signature: modifiers ":" vk}
}

IsModifier(vk) {
    return vk = 0x10 || vk = 0x11 || vk = 0x12 || vk = 0x5B || vk = 0x5C
        || (vk >= 0xA0 && vk <= 0xA5)
}

KeyFromVK(modifiers, vk) {
    return ((modifiers & 2) ? "^" : "") ((modifiers & 1) ? "!" : "")
        . ((modifiers & 4) ? "+" : "") ((modifiers & 8) ? "#" : "")
        . GetKeyName(Format("vk{:02X}", vk))
}

KeyLabel(key) {
    if key = ""
        return "未启用"
    try {
        p := ParseKey(key)
        return ((p.modifiers & 2) ? "Ctrl + " : "") ((p.modifiers & 1) ? "Alt + " : "")
            . ((p.modifiers & 4) ? "Shift + " : "") ((p.modifiers & 8) ? "Win + " : "")
            . GetKeyName(Format("vk{:02X}", p.vk))
    }
    return key
}

NextKeyId(added) {
    global WT
    used := Map()
    for , binding in WT.bindings
        used[binding.id] := true
    for binding in added
        used[binding.id] := true
    Loop 0xA000 {
        WT.nextKeyId := WT.nextKeyId >= 0xBFFF ? 0x2000 : WT.nextKeyId + 1
        if !used.Has(WT.nextKeyId)
            return WT.nextKeyId
    }
    throw Error("没有可用的快捷键注册编号。")
}

; 在原注册仍然生效时取得新注册。失败只释放新取得的组合，不动旧组合。
StageKeys(keys, winF11Hook := unset, allowWinF11Conflict := false, &failedIndex := unset) {
    global WT
    if !IsSet(winF11Hook)
        winF11Hook := WT.winF11Hook
    if keys.Length != Actions().Length
        throw ValueError("快捷键配置项数量不正确。")
    staged := {bindings: Map(), actions: Map(), added: [], conflicts: Map()}
    try {
        for index, key in keys {
            if key = ""
                continue
            failedIndex := index
            p := ParseKey(key), signature := p.signature
            if staged.actions.Has(signature)
                throw ValueError(Actions()[index].label " 与其他功能使用了同一个快捷键。")
            staged.actions[signature] := index
            useHook := p.vk = 0x7B || p.vk = 0x14 || (winF11Hook && signature = "8:122")
            if WT.bindings.Has(signature) && (WT.bindings[signature].hook != "") = useHook {
                staged.bindings[signature] := WT.bindings[signature]
                continue
            }
            binding := {id: useHook ? 0 : NextKeyId(staged.added), hook: "", action: index}
            ; F12 被 Windows 留给调试器；CapsLock 用钩子抑制大小写切换。
            ; 其余键用 RegisterHotKey 取得系统级冲突反馈。
            if useHook {
                binding.hook := "$" p.key
                Hotkey(binding.hook, HookPressed.Bind(signature, p.vk), "On T1")
                if WT.hooksPaused
                    Hotkey(binding.hook, "Off")
            } else if !DllCall("RegisterHotKey", "Ptr", A_ScriptHwnd, "Int", binding.id,
                "UInt", p.modifiers | 0x4000, "UInt", p.vk) {
                code := A_LastError
                message := Actions()[index].label "：" KeyLabel(key)
                    . " 注册失败，可能已被占用（Windows 错误 " code "）。"
                if !allowWinF11Conflict || signature != "8:122" || code != 1409
                    throw Error(message)
                staged.conflicts[index] := message
                continue
            }
            staged.added.Push(binding)
            staged.bindings[signature] := binding
        }
        failedIndex := 0
        return staged
    } catch Error as e {
        DiscardKeys(staged)
        throw e
    }
}

ReleaseBinding(binding) {
    if binding.hook != "" {
        try Hotkey(binding.hook, "Off")
    } else
        DllCall("UnregisterHotKey", "Ptr", A_ScriptHwnd, "Int", binding.id)
}

DiscardKeys(staged) {
    for binding in staged.added
        ReleaseBinding(binding)
}

CommitKeys(keys, staged) {
    global WT
    for signature, binding in WT.bindings {
        if !staged.bindings.Has(signature) || staged.bindings[signature] != binding
            ReleaseBinding(binding)
    }
    for signature, binding in staged.bindings
        binding.action := staged.actions[signature]
    WT.bindings := staged.bindings
    WT.keys := keys.Clone()
}

RegisterKeys(keys) {
    previousCritical := A_IsCritical
    Critical("On")
    try CommitKeys(keys, StageKeys(keys))
    finally Critical(previousCritical)
}

UnregisterKeys() {
    global WT
    for , binding in WT.bindings
        ReleaseBinding(binding)
    WT.bindings := Map()
    SetTimer(ResumeHooks, 0)
    WT.hooksPaused := false
}

StartKeys(requested := unset) {
    global WT
    if !IsSet(requested)
        requested := LoadKeys()
    WT.configuredKeys := requested.Clone()
    WT.keyErrors := Map()
    WT.keys := []
    Loop Actions().Length
        WT.keys.Push("")
    ; 一项错误不应使其他所有快捷键失效，也不覆盖磁盘上的用户配置。
    for index, key in requested {
        candidate := WT.keys.Clone(), candidate[index] := key
        try RegisterKeys(candidate)
        catch Error as e {
            WT.keyErrors[index] := e.Message
            WTLog("快捷键停用: " e.Message)
        }
    }
    UpdateSummary()
}

RegisteredAction(id, data) {
    global WT
    ; 回绕后丢弃旧编号对应其他组合的排队消息。低字只取四种修饰键。
    signature := (data & 0xF) ":" ((data >> 16) & 0xFFFF)
    binding := WT.bindings.Get(signature, 0)
    return binding && binding.hook = "" && binding.id = id ? binding.action : 0
}

HandleHotkey(id, data, *) {
    global WT
    if !WT.recorder && (index := RegisteredAction(id, data))
        ExecuteAction(index)
}

HookPressed(signature, vk, *) {
    global WT
    if !WT.recorder && WT.bindings.Has(signature)
        ExecuteAction(WT.bindings[signature].action)
    KeyWait(Format("vk{:02X}", vk))
}

ExecuteAction(index) {
    switch index {
        case 1: HideWindow(WinExist("A"))
        case 2: RestoreLatest()
        case 3: ShowManager()
        case 4: PositionWindow(WinExist("A"), "center")
        case 5: PositionWindow(WinExist("A"), "vertical")
        case 6: PositionWindow(WinExist("A"), "horizontal")
        case 7: RestoreAll()
        case 8: ShowSettings()
        case 9: StartTrayRecovery()
        case 10: ExitApp()
    }
}

SaveSettings(controls, status, preferences := unset, winF11Hook := unset) {
    global WT
    if !IsSet(winF11Hook)
        winF11Hook := WT.winF11Hook
    CancelRecording()
    keys := []
    WT.failedKey := 0
    for index, c in controls {
        if c.enabled.Value && c.key = "" {
            WT.failedKey := index
            status.Text := "启用的功能需要先录制快捷键。"
            return false
        }
        keys.Push(c.enabled.Value ? c.key : "")
    }
    previousCritical := A_IsCritical
    Critical("On")
    staged := 0, failedIndex := 0
    try {
        effective := keys.Clone(), errors := Map(), seen := Map()
        for index, key in keys {
            if key = ""
                continue
            if WT.keyErrors.Has(index) && key = WT.configuredKeys[index] {
                effective[index] := ""
                errors[index] := WT.keyErrors[index]
            }
            failedIndex := index
            try signature := ParseKey(key).signature
            catch Error as e {
                if !errors.Has(index)
                    throw e
                continue
            }
            if seen.Has(signature) {
                prior := seen[signature]
                ; 两行均未编辑，且其中一行启动时已隔离，才保留历史冲突。
                if (errors.Has(index) || errors.Has(prior))
                    && key = WT.configuredKeys[index] && keys[prior] = WT.configuredKeys[prior]
                    continue
                if prior <= WT.configuredKeys.Length && keys[prior] != WT.configuredKeys[prior]
                    failedIndex := prior
                throw Error("快捷键重复，请检查 " Actions()[failedIndex].label)
            }
            seen[signature] := index
            if winF11Hook && !WT.winF11Hook && errors.Has(index) && signature = "8:122" {
                effective[index] := key
                errors.Delete(index)
            }
        }
        staged := StageKeys(effective, winF11Hook, WT.winF11Hook && !winF11Hook, &failedIndex)
        for index, message in staged.conflicts {
            effective[index] := ""
            errors[index] := message
        }
        ; 保留其他 INI 段，只更新快捷键；写入失败时原注册、原配置均保留。
        temp := WT.ini ".tmp"
        if FileExist(WT.ini)
            FileCopy(WT.ini, temp, true)
        else if FileExist(temp)
            FileDelete(temp)
        for index, action in Actions()
            IniWrite(keys[index], temp, "Hotkeys", action.name)
        IniWrite(Integer(winF11Hook), temp, "Hotkeys", "WinF11Compatibility")
        if IsSet(preferences) {
            IniWrite(preferences.process, temp, "Interface", "ShowProcess")
            IniWrite(preferences.time, temp, "Interface", "ShowTime")
            resetLayout := WT.resetWidths || WT.showProcess != preferences.process || WT.showTime != preferences.time
            if resetLayout
                IniWrite("", temp, "Interface", "ColumnWidths")
        }
        FileMove(temp, WT.ini, true)
        CommitKeys(effective, staged)
        staged := 0
        WT.winF11Hook := winF11Hook
        WT.configuredKeys := keys.Clone(), WT.keyErrors := errors
        if IsSet(preferences) {
            WT.showProcess := preferences.process, WT.showTime := preferences.time
            if resetLayout {
                WT.resetWidths := false
                WT.listLayout := "reset"
            }
            ApplyListPreferences()
        }
        WT.warnings := WT.recoveryBlocked ? "恢复记录读取失败，暂不允许收起新窗口；请保留原记录并检查日志。" : ""
        status.Text := errors.Count ? "已保存；有 " errors.Count " 项快捷键暂不可用，原键位已保留。" : "已保存并生效。"
        UpdateSummary()
        return true
    } catch Error as e {
        WT.failedKey := failedIndex
        if IsObject(staged)
            DiscardKeys(staged)
        status.Text := e.Message
        return false
    } finally {
        Critical(previousCritical)
    }
}

FillSettings(keys) {
    global WT
    CancelRecording()
    for index, c in WT.controls {
        c.key := keys[index]
        c.enabled.Value := c.key != ""
    }
    RefreshKeyStates()
}

CloseSettings(decision := "") {
    global WT
    CancelRecording()
    if !ConfirmLeaveSettings(decision, "关闭")
        return false
    SaveManagerWidths()
    SetTimer(SettingsHint, 0)
    WT.hintRunning := false
    UpdateSettingsHover(0)
    WT.settings.Hide()
    return true
}

ConfirmLeaveSettings(decision := "", action := "退出") {
    global WT
    if HasUnsavedSettings() {
        if decision = ""
            decision := MsgBox("有尚未保存的设置，是否保存？`n`n是：保存并" action "`n否：放弃修改`n取消：继续编辑", "WindowTool", "YesNoCancel Icon? Default3 Owner" WT.settings.Hwnd)
        if decision = "Cancel"
            return false
        if decision = "Yes" || decision = "Save" {
            if !ApplySettings()
                return false
        } else {
            ClearConfigMessages()
            FillSettings(WT.configuredKeys.Length ? WT.configuredKeys : WT.keys)
            WT.processOption.Value := WT.showProcess
            WT.timeOption.Value := WT.showTime
            WT.startupRetry := -1
            WT.startupEnable.Value := WT.startupBaseline
            WT.resetWidths := false
            WT.winF11Option.Value := WT.winF11Hook
        }
    }
    return true
}

ActivateKeyField(c, *) {
    global WT
    if WT.recorder && WT.recorder.control = c
        CancelRecording()
    else
        StartRecording(c)
}

StartRecording(c, *) {
    global WT
    CancelRecording()
    for , binding in WT.bindings {
        if binding.hook != ""
            Hotkey(binding.hook, "Off")
    }
    WT.hooksPaused := true
    ih := InputHook("L0 T15")
    ih.KeyOpt("{All}", "NS")
    ; 新按下的修饰键也被抑制，避免录制 Win 组合时打开开始菜单。
    ih.OnKeyDown := RecordKey
    ih.OnKeyUp := RecordKeyUp
    ih.OnEnd := RecordingEnded
    down := Map()
    for name in ["LControl", "RControl", "LShift", "RShift", "LAlt", "RAlt", "LWin", "RWin"] {
        if GetKeyState(name, "P") {
            down[GetKeyVK(name)] := true
            ; 开始录制前已传给系统的键，必须允许其释放，避免粘住修饰键。
            ih.KeyOpt("{" name "}", "-S")
        }
    }
    WT.recorder := {hook: ih, control: c, down: down}
    WT.keyStatus.Text := "Esc 取消 · 15 秒超时"
    RefreshKeyStates()
    ih.Start()
    SetTimer(WatchRecording, 100)
}

RecordKey(ih, vk, sc) {
    global WT
    if !WT.recorder || WT.recorder.hook != ih
        return
    if IsModifier(vk) {
        WT.recorder.down[vk] := true
        return
    }
    if vk = 0x1B {
        CancelRecording()
        return
    }
    modifiers := 0
    for modifierVK in WT.recorder.down
        modifiers |= (modifierVK = 0x11 || modifierVK = 0xA2 || modifierVK = 0xA3) ? 2
            : (modifierVK = 0x12 || modifierVK = 0xA4 || modifierVK = 0xA5) ? 1
            : (modifierVK = 0x10 || modifierVK = 0xA0 || modifierVK = 0xA1) ? 4 : 8
    if !modifiers {
        WT.keyStatus.Text := "请加入 Ctrl / Alt / Shift / Win"
        return
    }
    c := WT.recorder.control
    ClearConfigMessages()
    c.key := KeyFromVK(modifiers, vk)
    c.enabled.Value := true
    CancelRecording()
    WT.keyStatus.Text := HasUnsavedSettings() ? "有未应用的修改" : "快捷键未变化"
}

RecordKeyUp(ih, vk, sc) {
    global WT
    if WT.recorder && WT.recorder.hook = ih && WT.recorder.down.Has(vk)
        WT.recorder.down.Delete(vk)
}

RecordingEnded(ih) {
    global WT
    if WT.recorder && WT.recorder.hook = ih {
        WT.recorder := 0
        SetTimer(WatchRecording, 0)
        SetTimer(ResumeHooks, 50)
        RefreshKeyStates()
        WT.keyStatus.Text := "录制已结束，未修改"
    }
}

CancelRecording() {
    global WT
    if WT.recorder {
        ih := WT.recorder.hook
        WT.recorder := 0
        SetTimer(WatchRecording, 0)
        ih.Stop()
        SetTimer(ResumeHooks, 50)
        RefreshKeyStates()
        WT.keyStatus.Text := HasUnsavedSettings() ? "有未应用的修改" : ""
    }
}

WatchRecording() {
    global WT
    if WT.recorder && (!WT.settings || !WinActive("ahk_id " WT.settings.Hwnd)) {
        CancelRecording()
        WT.keyStatus.Text := "失去焦点，录制已取消"
    }
}

ResumeHooks() {
    global WT
    if WT.recorder
        return
    for name in ["Ctrl", "Shift", "Alt", "LWin", "RWin", "CapsLock", "F11", "F12"] {
        if GetKeyState(name, "P")
            return
    }
    for , binding in WT.bindings {
        if binding.hook != ""
            Hotkey(binding.hook, "On")
    }
    WT.hooksPaused := false
    SetTimer(ResumeHooks, 0)
}
