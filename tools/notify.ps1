param([string]$Message = "DSH turn done")
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$ni = New-Object System.Windows.Forms.NotifyIcon
$ni.Icon = [System.Drawing.SystemIcons]::Information
$ni.Visible = $true
$ni.BalloonTipTitle = "DSH"
$ni.BalloonTipText = $Message
$ni.ShowBalloonTip(8000)
Start-Sleep -Seconds 8
$ni.Dispose()
