Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'

function RoundRect([double]$x,[double]$y,[double]$w,[double]$h,[double]$r){
  $p = New-Object System.Drawing.Drawing2D.GraphicsPath
  $d = 2*$r
  $p.AddArc($x,$y,$d,$d,180,90)
  $p.AddArc($x+$w-$d,$y,$d,$d,270,90)
  $p.AddArc($x+$w-$d,$y+$h-$d,$d,$d,0,90)
  $p.AddArc($x,$y+$h-$d,$d,$d,90,90)
  $p.CloseFigure()
  return $p
}

$W = 512; $H = 512
$bmp = New-Object System.Drawing.Bitmap $W,$H
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode    = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.InterpolationMode= [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g.PixelOffsetMode  = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$g.Clear([System.Drawing.Color]::Transparent)

# ---- background rounded-rect gradient ----
$bgPath   = RoundRect 10 10 492 492 112
$bgBrush  = New-Object System.Drawing.Drawing2D.LinearGradientBrush ([System.Drawing.Point]::new(30,20)),([System.Drawing.Point]::new(482,492)),([System.Drawing.Color]::FromArgb(255,28,42,74)),([System.Drawing.Color]::FromArgb(255,9,12,22))
$g.FillPath($bgBrush,$bgPath)
$bordPen  = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(110,96,150,235)),4
$g.DrawPath($bordPen,$bgPath)

# subtle glow
$glow = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(28,90,160,255))
$g.FillEllipse($glow,40,20,320,320)

# ---- disk body ----
$disk = RoundRect 96 132 316 212 46
$diskBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush ([System.Drawing.Point]::new(96,132)),([System.Drawing.Point]::new(96,344)),([System.Drawing.Color]::FromArgb(255,104,164,255)),([System.Drawing.Color]::FromArgb(255,40,98,222))
$g.FillPath($diskBrush,$disk)
$diskPen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(255,205,228,255)),5
$g.DrawPath($diskPen,$disk)

# top highlight
$hl = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(55,255,255,255))
$g.FillEllipse($hl,112,146,284,78)

# spindle holes
$hole = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(130,12,26,58))
$g.FillEllipse($hole,132,206,44,44)
$g.FillEllipse($hole,132,270,44,44)

# data lines
$lineBrush = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(155,225,238,255))
$g.FillRectangle($lineBrush,206,214,168,16)
$g.FillRectangle($lineBrush,206,250,120,16)
$g.FillRectangle($lineBrush,206,286,150,16)

# LED
$led = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255,86,240,168))
$g.FillEllipse($led,352,300,24,24)

# ---- expand badge: green circle + plus ----
$gb = New-Object System.Drawing.Drawing2D.LinearGradientBrush ([System.Drawing.Point]::new(312,252)),([System.Drawing.Point]::new(472,412)),([System.Drawing.Color]::FromArgb(255,64,224,132)),([System.Drawing.Color]::FromArgb(255,20,158,92))
$g.FillEllipse($gb,318,256,148,148)
$bp = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(255,236,255,246)),8
$g.DrawEllipse($bp,318,256,148,148)
$plusPen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White),26
$plusPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
$plusPen.EndCap   = [System.Drawing.Drawing2D.LineCap]::Round
$cx = 392; $cy = 330; $hl2 = 38
$g.DrawLine($plusPen,$cx-$hl2,$cy,$cx+$hl2,$cy)
$g.DrawLine($plusPen,$cx,$cy-$hl2,$cx,$cy+$hl2)

$g.Dispose()

# ---- save ----
$dir = "C:\Users\Administrator\Desktop\d"
$bmp.Save("$dir\app_icon_512.png",[System.Drawing.Imaging.ImageFormat]::Png)
foreach($s in 256,128,64){
  $tb = New-Object System.Drawing.Bitmap $s,$s
  $tg = [System.Drawing.Graphics]::FromImage($tb)
  $tg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $tg.SmoothingMode     = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $tg.PixelOffsetMode   = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $tg.DrawImage($bmp,0,0,$s,$s)
  $tg.Dispose()
  $tb.Save("$dir\app_icon_$s.png",[System.Drawing.Imaging.ImageFormat]::Png)
  $tb.Dispose()
}
$bmp.Dispose()
"done"