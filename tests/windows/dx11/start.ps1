param([string]$TaskName = 'BitDX11Overlay', [string]$ScriptName = 'interactive.py')
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$python = (& python -c 'import sys; print(sys.executable)').Trim()
$action = New-ScheduledTaskAction -Execute $python -Argument "-u `"$root\$ScriptName`"" -WorkingDirectory $root
$principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $TaskName -Action $action -Principal $principal -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName
