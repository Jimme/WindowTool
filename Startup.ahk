; SPDX-License-Identifier: GPL-2.0-or-later
; Copyright (C) 2026 JimmeYoumu
; 当前用户的交互式管理员登录任务，不保存密码。
StartupSID() {
    token := 0
    if !DllCall("Advapi32\OpenProcessToken", "Ptr", DllCall("GetCurrentProcess", "Ptr"),
        "UInt", 8, "Ptr*", &token)
        throw OSError()
    try {
        size := 0
        DllCall("Advapi32\GetTokenInformation", "Ptr", token, "Int", 1, "Ptr", 0, "UInt", 0, "UInt*", &size)
        data := Buffer(size)
        if !DllCall("Advapi32\GetTokenInformation", "Ptr", token, "Int", 1, "Ptr", data, "UInt", size, "UInt*", &size)
            throw OSError()
        text := 0
        if !DllCall("Advapi32\ConvertSidToStringSidW", "Ptr", NumGet(data, 0, "Ptr"), "Ptr*", &text)
            throw OSError()
        try return StrGet(text)
        finally DllCall("LocalFree", "Ptr", text)
    } finally DllCall("CloseHandle", "Ptr", token)
}

StartupFolder() {
    service := ComObject("Schedule.Service")
    service.Connect()
    return service.GetFolder("\")
}

StartupName(sid) => "WindowTool.AdminStartup." sid
StartupMarker() => "WindowTool interactive startup v1"

StartupTask(folder, name) {
    ; 枚举包含隐藏任务，避免把“尚未创建”和 COM 访问失败混为一谈。
    for task in folder.GetTasks(1) {
        if StrLower(task.Name) = StrLower(name)
            return task
    }
    return 0
}

StartupOwned(task) {
    if task.Definition.RegistrationInfo.Source != StartupMarker()
        throw Error("同名任务不属于 WindowTool，未作修改。")
}

StartupDefinition(service, sid, path) {
    task := service.NewTask(0)
    task.RegistrationInfo.Source := StartupMarker()
    task.RegistrationInfo.Description := "当前用户登录后延迟 10 秒，以管理员权限运行 WindowTool。"
    task.Principal.UserId := sid
    task.Principal.LogonType := 3 ; TASK_LOGON_INTERACTIVE_TOKEN
    task.Principal.RunLevel := 1 ; TASK_RUNLEVEL_HIGHEST
    trigger := task.Triggers.Create(9) ; TASK_TRIGGER_LOGON
    trigger.UserId := sid
    trigger.Delay := "PT10S"
    action := task.Actions.Create(0)
    action.Path := path
    SplitPath(path, , &directory)
    action.WorkingDirectory := directory
    task.Settings.DisallowStartIfOnBatteries := false
    task.Settings.StopIfGoingOnBatteries := false
    task.Settings.ExecutionTimeLimit := "PT0S"
    task.Settings.MultipleInstances := 2 ; IGNORE_NEW
    task.Settings.AllowDemandStart := true
    task.Settings.Enabled := true
    return task
}

; 只迁移当前用户启动目录中、无参数且指向当前 EXE 的快捷方式。
StartupLinks(path) {
    links := []
    Loop Files A_Startup "\*.lnk" {
        FileGetShortcut(A_LoopFileFullPath, &target, , &args)
        if StrLower(target) = StrLower(path) && args = ""
            links.Push(A_LoopFileFullPath)
    }
    return links
}

ConfigureStartup(enable, sid, testName := "") {
    if StartupIsPreview() && testName = ""
        throw Error("预览模式不能修改正式自启动任务。")
    if !A_IsAdmin || StartupSID() != sid
        throw Error("请使用当前用户的管理员权限设置，不能改用另一个账户授权。")
    if !A_IsCompiled
        throw Error("请从准备长期使用的 WindowTool.exe 设置自启动。")
    ; 独立集成测试仅可使用测试命名空间，正常入口不传此参数。
    if testName != "" && !RegExMatch(testName, "^WindowTool\.Test\.Startup\.\d+$")
        throw Error("无效的测试任务名称。")
    folder := StartupFolder(), name := testName != "" ? testName : StartupName(sid)
    old := StartupTask(folder, name)
    if old
        StartupOwned(old)
    if !enable {
        if old
            folder.DeleteTask(name, 0)
        return
    }
    service := ComObject("Schedule.Service")
    service.Connect()
    definition := StartupDefinition(service, sid, A_ScriptFullPath)
    oldXML := old ? old.Xml : ""
    moved := [], taskWritten := false
    try {
        folder.RegisterTaskDefinition(name, definition, 6, sid, , 3)
        taskWritten := true
        registered := folder.GetTask(name)
        VerifyStartupRegistration(registered, A_ScriptFullPath)
        for link in StartupLinks(A_ScriptFullPath) {
            backup := link ".WindowTool-disabled"
            if FileExist(backup)
                throw Error("已有快捷方式备份，请先检查：" backup)
            FileMove(link, backup)
            moved.Push({original: link, backup: backup})
        }
    } catch Error as e {
        rollback := ""
        for item in moved {
            try FileMove(item.backup, item.original)
            catch Error as restoreError
                rollback .= "`n快捷方式恢复失败：" restoreError.Message
        }
        try {
            if taskWritten {
                if oldXML != ""
                    folder.RegisterTask(name, oldXML, 6, sid, , 3)
                else
                    folder.DeleteTask(name, 0)
            }
        } catch Error as restoreError
            rollback .= "`n任务回滚失败：" restoreError.Message
        throw Error(e.Message rollback)
    }
}

StartupHelper() {
    if A_Args.Length != 2
        ExitApp(2)
    try {
        ConfigureStartup(A_Args[1] = "--startup-enable", A_Args[2])
        ExitApp(0)
    } catch Error as e {
        MsgBox(StartupErrorText(e), "WindowTool", "Iconx")
        ExitApp(1)
    }
}

StartupHelpText() {
    global WT
    return "登录后延迟 10 秒以管理员身份启动。应用修改时可能需要授权。"
        . "`n启用时备份匹配的旧启动快捷方式，关闭后不会自动恢复。"
        . "`n`n" WT.startupDetails
}

VerifyStartupRegistration(task, path) {
    StartupOwned(task)
    if !task.Enabled
        throw Error("任务注册后仍未启用。")
    issues := StartupIssues(task.Definition, path)
    if issues != ""
        throw Error("任务注册后校验失败：" RTrim(issues, "`r`n"))
}

StartupConfirmed(enable) {
    global WT
    return WT.startupChecked >= 0 && !WT.startupWarning
        && (enable ? WT.startupPresent && WT.startupBaseline : !WT.startupPresent)
}

EnsureStartupStatus() {
    global WT
    if (WT.tabs.Value = 2 || WT.tabs.Value = 4)
        && (WT.startupChecked < 0 || UptimeMs() - WT.startupChecked >= 5000)
        RefreshStartup()
}

RefreshStartup(resetChoice := false, folderProvider := StartupFolder) {
    global WT
    try {
        task := StartupTask(folderProvider.Call(), StartupName(StartupSID()))
        if task {
            StartupOwned(task)
            definition := task.Definition
            issues := StartupIssues(definition, A_ScriptFullPath)
            status := !task.Enabled ? "任务已停用" : issues != "" ? "已配置，需要处理" : "已启用"
            WT.startupDetails := status
                . (issues != "" ? "`r`n" RTrim(issues, "`r`n") : "") "`r`n上次运行结果：" StartupResult(task.LastTaskResult)
                . "`r`n任务路径：" (definition.Actions.Count ? definition.Actions.Item(1).Path : "无执行程序")
            note := issues != "" ? "配置详情请到“状态与诊断”查看。" : "启用后在登录时延迟 10 秒启动。"
        } else {
            status := "未启用"
            note := "启用后在登录时延迟 10 秒启动。"
            WT.startupDetails := "未配置 WindowTool 管理员自启动任务。"
        }
        WT.startupPresent := !!task
        SyncStartupChoice(!!task && task.Enabled, resetChoice)
        WT.startupEnable.Enabled := A_IsCompiled && !StartupIsPreview()
        WT.startupRepair.Enabled := WT.startupEnable.Enabled && !!task && issues != ""
        if StartupIsPreview() {
            note := "预览模式只读，不会修改正式自启动。"
            WT.startupDetails .= "`r`n预览模式禁止修改正式自启动。"
        }
        if !A_IsCompiled {
            note := "源码模式只读；请从安装的 EXE 设置。"
            WT.startupDetails .= "`r`n源码运行模式仅查看；请从正式安装的 EXE 设置。"
        }
        WT.startupStatus.Text := status
        WT.startupNote.Text := WT.startupRepair.Enabled ? "修复将立即启用自启，可能需要管理员授权。" : note
        WT.startupWarning := task && issues != ""
    } catch Error as e {
        WT.startupChecked := -1
        WT.startupStatus.Text := "无法读取登录启动状态"
        WT.startupNote.Text := StartupChoicePending()
            ? "自启修改尚未应用，请重新检测。" : "请到“状态与诊断”查看详细原因。"
        WT.startupDetails := "无法读取自启动状态：" e.Message
        WT.startupWarning := true
        WT.startupEnable.Enabled := false
        WT.startupRepair.Enabled := false
    }
    WT.startupLabel := WT.startupStatus.Text
    WT.startupStatus.Text := (WT.startupWarning ? "⚠  " : WT.startupBaseline ? "✓  " : "○  ") WT.startupStatus.Text
    UpdateStartupStatusColor()
    WT.startupRepair.Visible := WT.tabs.Value = 2 && WT.startupRepair.Enabled
    if WT.startupRetry != -1 && StartupConfirmed(WT.startupRetry)
        WT.startupRetry := -1
    WT.configButtons[4].Enabled := HasUnsavedSettings()
    ; 查询成功不一定表示之前失败的操作已经完成，须核对原目标。
    if WT.startupGoal != -1 && StartupConfirmed(WT.startupGoal) {
        WT.startupGoal := -1
        if WT.activeIssues.Has("startup") {
            WT.activeIssues.Delete("startup")
            UpdateSummary()
        }
    }
    if WT.startupChecked >= 0 && WT.startupGoal = -1 && InStr(WT.pageMessages.Get(2, ""), "自启未") = 1 {
        WT.pageMessages[2] := ""
        if WT.statusPage = 2
            WT.keyStatus.Text := HasUnsavedSettings() ? "有未应用的修改" : ""
    }
}

SyncStartupChoice(enabled, resetChoice := false) {
    global WT
    hasPendingChoice := StartupChoicePending()
    WT.startupChecked := UptimeMs()
    WT.startupBaseline := enabled
    if resetChoice || !hasPendingChoice
        WT.startupEnable.Value := enabled
}

StartupChoicePending() {
    global WT
    return WT.startupEnable.Value != WT.startupBaseline || WT.startupRetry = WT.startupEnable.Value
}

ChangeStartup(enable) {
    global WT
    if StartupIsPreview()
        return false
    WT.startupEnable.Enabled := false
    WT.startupRepair.Enabled := false
    ok := false
    try {
        sid := StartupSID()
        if A_IsAdmin
            ConfigureStartup(enable, sid)
        else {
            command := '*RunAs "' A_ScriptFullPath '" --startup-' (enable ? "enable" : "disable") ' "' sid '"'
            code := RunWait(command, A_ScriptDir)
            if code != 0
                throw Error("未能完成设置（退出码 " code "）。")
        }
        ok := true
    } catch Error as e {
        WT.lastError := StartupErrorText(e)
        WT.activeIssues["startup"] := WT.lastError
        MsgBox(WT.lastError, "WindowTool", "Icon!")
    }
    ; 写入后必须再读确认。检测失败或实际值不符时保留用户选择。
    WT.startupGoal := enable
    RefreshStartup()
    verified := ok && StartupConfirmed(enable)
    if ok && !verified {
        WT.lastError := "登录启动状态未确认，请重新检测并核对任务配置。"
        WT.activeIssues["startup"] := WT.lastError
    }
    if verified {
        ; “立即修复”成功后也要同步选择，避免下次应用撤销修复。
        WT.startupRetry := -1
        WT.startupEnable.Value := enable
        WT.configButtons[4].Enabled := HasUnsavedSettings()
    }
    UpdateSummary()
    return verified
}

StartupIsPreview() {
    global WT_TEST
    return IsSet(WT_TEST) && WT_TEST
}

; 只接受等值的零时长或十秒，兼容任务计划程序补齐的零分量。
StartupDurationMatches(value, seconds) {
    return RegExMatch(value, "^P(?:0+D)?T(?:0+H)?(?:0+M)?0*" seconds "(?:\.0+)?S$")
        || (seconds = 0 && RegExMatch(value, "^P(?:0+D|T0+H(?:0+M)?|T0+M)$"))
}

StartupIssues(definition, currentPath) {
    issues := ""
    if definition.Actions.Count != 1 || definition.Actions.Item(1).Type != 0
        issues .= "执行动作异常。`r`n"
    else {
        action := definition.Actions.Item(1)
        if !FileExist(action.Path)
            issues .= "启动程序不存在。`r`n"
        if StrLower(action.Path) != StrLower(currentPath)
            issues .= "任务指向其他安装路径，可更新为当前路径。`r`n"
        if action.Arguments != ""
            issues .= "启动参数与默认配置不同。`r`n"
        SplitPath(currentPath, , &expectedDirectory)
        if !DirExist(action.WorkingDirectory)
            issues .= "工作目录不存在。`r`n"
        else if RTrim(action.WorkingDirectory, "\") != RTrim(expectedDirectory, "\")
            issues .= "工作目录与程序目录不同。`r`n"
    }
    if definition.Principal.RunLevel != 1 || definition.Principal.LogonType != 3
        issues .= "未使用交互会话的最高权限。`r`n"
    if !StartupDurationMatches(definition.Settings.ExecutionTimeLimit, 0)
        issues .= "执行时限应为无限制。`r`n"
    if definition.Settings.DisallowStartIfOnBatteries
        issues .= "电池供电时无法启动。`r`n"
    if definition.Settings.StopIfGoingOnBatteries
        issues .= "切换到电池供电时会停止。`r`n"
    if definition.Settings.MultipleInstances != 2
        issues .= "任务重复启动策略应为忽略新实例。`r`n"
    validLogon := false
    expectedSid := StartupSID()
    if AccountSID(definition.Principal.UserId) != expectedSid
        issues .= "任务账户不是当前用户。`r`n"
    for trigger in definition.Triggers {
        if trigger.Type = 9 && trigger.Enabled && AccountSID(trigger.UserId) = expectedSid {
            validLogon := true
            if !StartupDurationMatches(trigger.Delay, 10)
                issues .= "登录延迟应为 10 秒。`r`n"
        }
    }
    if definition.Triggers.Count != 1
        issues .= "应仅有一个登录触发器。`r`n"
    if !validLogon
        issues .= "缺少有效的用户登录触发器。`r`n"
    return issues
}

AccountSID(account) {
    if RegExMatch(account, "^S-1-\d+(-\d+)+$")
        return account
    if account = ""
        return ""
    sidSize := 0, domainSize := 0, use := 0
    DllCall("Advapi32\LookupAccountNameW", "Ptr", 0, "Str", account, "Ptr", 0,
        "UInt*", &sidSize, "Ptr", 0, "UInt*", &domainSize, "UInt*", &use)
    if !sidSize
        return ""
    sid := Buffer(sidSize), domain := Buffer(Max(2, domainSize * 2)), result := 0
    if !DllCall("Advapi32\LookupAccountNameW", "Ptr", 0, "Str", account, "Ptr", sid,
        "UInt*", &sidSize, "Ptr", domain, "UInt*", &domainSize, "UInt*", &use)
        return ""
    if !DllCall("Advapi32\ConvertSidToStringSidW", "Ptr", sid, "Ptr*", &result)
        return ""
    try return StrGet(result)
    finally DllCall("LocalFree", "Ptr", result)
}

StartupResult(code) {
    switch code {
        case 0: return "正常结束"
        case 0x41301: return "正在运行"
        case 0x41303: return "尚未运行"
        default: return Format("0x{:08X}（请检查任务计划程序与防护记录）", code & 0xFFFFFFFF)
    }
}

StartupErrorText(e) {
    code := HasProp(e, "Number") ? e.Number & 0xFFFF : 0
    hint := code = 1223 ? "管理员授权已取消。" : code = 5 || InStr(e.Message, "80070005")
        ? "权限不足，请使用当前账户的管理员授权。"
        : "请检查任务计划程序权限和安全软件的具体提示；若提示备份冲突，请先检查现有备份。"
    return "自启动设置未完成。`n" hint "`n`n详细信息：" e.Message
}
