param([string]$TaskName = 'BitWindowEvents')
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$python = (& python -c 'import sys; print(sys.executable)').Trim()
$action = New-ScheduledTaskAction -Execute $python -Argument "-u `"$root\interactive.py`"" -WorkingDirectory $root
$principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $TaskName -Action $action -Principal $principal -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName
