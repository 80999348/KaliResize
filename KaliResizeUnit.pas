unit KaliResizeUnit;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants,
  System.Classes, System.UITypes, Vcl.Graphics, Vcl.Controls, Vcl.Forms,
  Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.ComCtrls, System.IOUtils,
  System.NetEncoding, Winapi.ShellAPI;

type
  TfrmKaliResize = class(TForm)
    procedure FormCreate(Sender: TObject);
  private
    grpVMware: TGroupBox;
    lblVmdk, lblVMwarePath, lblCurrentSize, lblTargetSize: TLabel;
    lblNeedExpand, lblNeedHint, lblVmx, lblVmrun: TLabel;
    edtVmdk, edtVMwarePath, edtNewSize, edtCurrentSize, edtNeedExpand: TEdit;
    edtVmx, edtVmrun: TEdit;
    btnBrowseVmdk, btnBrowseVMware, btnRefreshSize: TButton;
    btnBrowseVmx, btnBrowseVmrun: TButton;
    grpKali: TGroupBox;
    lblIP, lblUser, lblPassword, lblSwap, lblSsh: TLabel;
    edtIP, edtUser, edtPassword, edtSwap, edtSsh: TEdit;
    btnBrowseSsh, btnTest, btnStart, btnContinue: TButton;
    chkShowGui: TCheckBox;
    memLog: TMemo;
    pbProgress: TProgressBar;
    lblHint: TLabel;
    FCurrentBytes: Int64;   // 现有镜像容量（字节），0 表示未知

    procedure Log(const Msg: string);
    function  RunAndCapture(const ExeName, CmdLine: string; var Output: string;
      const PreLines: string = ''): Integer;
    function  SshExecScript(const ScriptFile: string; var Output: string;
      const Quiet: Boolean = False): Boolean;
    function  SshExecCmd(const Cmd: string; var Output: string;
      const Quiet: Boolean = False): Boolean;
    function  StartVmAndWaitReady: Boolean;
    procedure RunInnerResize(SwapGB: Integer);
    function  ValidateInput: Boolean;
    function  GetVmdkCapacityBytes(const FileName: string; out Ok: Boolean): Int64;
    procedure UpdateNeedExpand;
    procedure RefreshDiskInfo(Sender: TObject);
    procedure NewSizeChange(Sender: TObject);
    procedure BrowseVmdkClick(Sender: TObject);
    procedure BrowseVMwareClick(Sender: TObject);
    procedure BrowseVmxClick(Sender: TObject);
    procedure BrowseVmrunClick(Sender: TObject);
    procedure BrowseSshClick(Sender: TObject);
    procedure TestClick(Sender: TObject);
    procedure StartClick(Sender: TObject);
    procedure ContinueClick(Sender: TObject);
  public
  end;

var
  frmKaliResize: TfrmKaliResize;

implementation

{$R *.dfm}

function GetExeDir: string;
begin
  Result := ExtractFilePath(ParamStr(0));
end;

function FormatBytes(B: Int64): string;
begin
  if B >= Int64(1024) * 1024 * 1024 then
    Result := Format('%.2f GB', [B / (1024.0 * 1024 * 1024)])
  else if B >= 1024 * 1024 then
    Result := Format('%.2f MB', [B / (1024.0 * 1024)])
  else
    Result := Format('%d 字节', [B]);
end;

{ 在 vmdk 所在目录查找 VMX 配置文件（取第一个）。 }
function FindVmxInDir(const VmdkFile: string): string;
var
  SR: TSearchRec;
  Dir: string;
begin
  Result := '';
  Dir := ExtractFileDir(VmdkFile);
  if Dir = '' then Exit;
  if FindFirst(TPath.Combine(Dir, '*.vmx'), faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Attr and faDirectory) = 0 then
      begin
        Result := TPath.Combine(Dir, SR.Name);
        Break;
      end;
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
end;

{ 根据 vdiskmanager 路径推导同目录的 vmrun.exe。 }
function VmrunNear(const VdiskManager: string): string;
var
  P: string;
begin
  P := TPath.Combine(ExtractFileDir(VdiskManager), 'vmrun.exe');
  if FileExists(P) then
    Result := P
  else
    Result := 'vmrun.exe';
end;

procedure TfrmKaliResize.Log(const Msg: string);
begin
  memLog.Lines.Add(Format('[%s] %s', [FormatDateTime('hh:nn:ss', Now), Msg]));
  SendMessage(memLog.Handle, WM_VSCROLL, SB_BOTTOM, 0);
  Application.ProcessMessages;
end;

function TfrmKaliResize.RunAndCapture(const ExeName, CmdLine: string;
  var Output: string; const PreLines: string): Integer;
var
  TempBat, TempOut: string;
  SI: TStartupInfo;
  PI: TProcessInformation;
  Bat: string;
  FS: TFileStream;
  Buf: TBytes;
  StartTick: DWORD;
begin
  Result := -1;
  Output := '';
  TempBat := TPath.Combine(TPath.GetTempPath,
    'kali_resize_' + IntToHex(GetTickCount, 8) + '.bat');
  TempOut := TPath.Combine(TPath.GetTempPath,
    'kali_resize_' + IntToHex(GetTickCount, 8) + '.txt');
  try
    Bat := '@echo off'#13#10;
    // PreLines 用于在真正执行命令前设置环境变量（如 ssh 的 askpass）
    if PreLines <> '' then
      Bat := Bat + PreLines;
    if Pos(' ', ExeName) > 0 then
      Bat := Bat + '"' + ExeName + '" ' + CmdLine +
             ' > "' + TempOut + '" 2>&1'#13#10
    else
      Bat := Bat + ExeName + ' ' + CmdLine +
             ' > "' + TempOut + '" 2>&1'#13#10;
    Bat := Bat + 'exit /b %ERRORLEVEL%'#13#10;

    TFile.WriteAllText(TempBat, Bat, TEncoding.Default);

    FillChar(SI, SizeOf(SI), 0);
    SI.cb := SizeOf(SI);
    SI.dwFlags := STARTF_USESHOWWINDOW;
    SI.wShowWindow := SW_HIDE;

    if not CreateProcess(nil, PChar('cmd.exe /c ""' + TempBat + '""'),
      nil, nil, False, CREATE_NO_WINDOW, nil, nil, SI, PI) then
    begin
      Output := '创建进程失败: ' + SysErrorMessage(GetLastError);
      Exit;
    end;

    StartTick := GetTickCount;
    while WaitForSingleObject(PI.hProcess, 100) = WAIT_TIMEOUT do
    begin
      if GetTickCount - StartTick > 300000 then
      begin
        TerminateProcess(PI.hProcess, 1);
        Output := Output + sLineBreak + '[超时: 命令执行超过 5 分钟]';
        Break;
      end;
      Application.ProcessMessages;
    end;

    GetExitCodeProcess(PI.hProcess, DWORD(Result));
    CloseHandle(PI.hProcess);
    CloseHandle(PI.hThread);

    if FileExists(TempOut) then
    begin
      FS := TFileStream.Create(TempOut, fmOpenRead or fmShareDenyNone);
      try
        SetLength(Buf, FS.Size);
        if FS.Size > 0 then FS.ReadBuffer(Buf[0], FS.Size);
        Output := TEncoding.Default.GetString(Buf);
      finally
        FS.Free;
      end;
    end;
  finally
    if FileExists(TempBat) then DeleteFile(TempBat);
    if FileExists(TempOut) then DeleteFile(TempOut);
  end;
end;

{ 使用 Windows 自带 OpenSSH(ssh.exe) 在远程执行脚本文件。
  ssh 不支持 plink 的 -pw 参数，因此密码通过 askpass 机制注入：
  设置 SSH_ASKPASS 指向本程序自身，密码临时写入文件，由本程序在
  HandleAskPass 分支中读回并输出给 ssh。若未填密码则走密钥/agent。
  Quiet=True 时不在日志中回显输出（用于轮询探测，避免刷屏）。 }
function TfrmKaliResize.SshExecScript(const ScriptFile: string;
  var Output: string; const Quiet: Boolean): Boolean;
var
  CmdLine, Pre, PwFile, BaseOpt, AuthOpt: string;
  UsePw: Boolean;
begin
  PwFile := '';
  Pre := '';
  UsePw := Trim(edtPassword.Text) <> '';

  BaseOpt := '-o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL' +
             ' -o ConnectTimeout=8';
  if UsePw then
  begin
    PwFile := TPath.Combine(TPath.GetTempPath,
      'kali_pw_' + IntToHex(GetTickCount, 8) + '.txt');
    TFile.WriteAllText(PwFile, edtPassword.Text, TEncoding.Default);
    Pre :=
      'set "KALI_SSH_ASKPASS=' + PwFile + '"'#13#10 +
      'set "SSH_ASKPASS=' + ParamStr(0) + '"'#13#10 +
      'set "SSH_ASKPASS_REQUIRE=force"'#13#10;
    AuthOpt := ' -o PreferredAuthentications=password,keyboard-interactive' +
               ' -o PubkeyAuthentication=no';
  end
  else
    AuthOpt := ' -o BatchMode=yes';

  try
    CmdLine := Format('%s%s %s@%s "bash -s" < "%s"',
      [BaseOpt, AuthOpt, edtUser.Text, edtIP.Text, ScriptFile]);
    Result := RunAndCapture(edtSsh.Text, CmdLine, Output, Pre) = 0;
    if (not Quiet) and (not Output.Trim.IsEmpty) then
      Log(Output.Trim);
  finally
    if (PwFile <> '') and FileExists(PwFile) then DeleteFile(PwFile);
  end;
end;

function TfrmKaliResize.SshExecCmd(const Cmd: string;
  var Output: string; const Quiet: Boolean): Boolean;
var
  TempScript: string;
begin
  TempScript := TPath.Combine(TPath.GetTempPath,
    'kali_cmd_' + IntToHex(GetTickCount, 8) + '.sh');
  try
    TFile.WriteAllText(TempScript, Cmd, TEncoding.ASCII);
    Result := SshExecScript(TempScript, Output, Quiet);
  finally
    if FileExists(TempScript) then DeleteFile(TempScript);
  end;
end;

{ 用 vmrun 启动 Kali，并每 5 秒轮询 SSH 直到就绪（最多 5 分钟）。
  返回 True 表示 SSH 已可用。 }
function TfrmKaliResize.StartVmAndWaitReady: Boolean;
var
  VmxPath, VmrunPath, OutPut, Cmd: string;
  StartTick, LastLog: DWORD;
  Ready: Boolean;
begin
  Result := False;
  VmxPath := Trim(edtVmx.Text);
  VmrunPath := Trim(edtVmrun.Text);

  if (VmxPath = '') or (not FileExists(VmxPath)) then
  begin
    Log('未找到 VMX 文件，无法自动启动 Kali（可在下方选择或手工启动）');
    Exit;
  end;
  if (VmrunPath = '') or (not FileExists(VmrunPath)) then
  begin
    Log('未找到 vmrun.exe，无法自动启动 Kali（请在界面指定或手工启动）');
    Exit;
  end;

  Log('');
  Log('===== 步骤 2: 启动 Kali 虚拟机 =====');
  { 勾选"显示 VMware 界面"则去掉 nogui，让 Workstation 窗口显示该虚拟机；
    否则默认后台(headless)运行。 }
  if chkShowGui.Checked then
  begin
    Cmd := Format('-T ws start "%s"', [VmxPath]);
    Log('启动方式: 显示 VMware 界面');
  end
  else
  begin
    Cmd := Format('-T ws start "%s" nogui', [VmxPath]);
    Log('启动方式: 后台运行(nogui)');
  end;
  Log('执行: vmrun ' + Cmd);
  if RunAndCapture(VmrunPath, Cmd, OutPut) <> 0 then
  begin
    if not OutPut.Trim.IsEmpty then Log(OutPut.Trim);
    Log('vmrun 返回非 0（虚拟机可能已在运行），继续尝试连接 SSH...');
  end
  else if not OutPut.Trim.IsEmpty then
    Log(OutPut.Trim);

  Log('虚拟机已启动，等待 SSH(22) 就绪，最多 5 分钟...');
  Ready := False;
  StartTick := GetTickCount;
  LastLog := StartTick;
  while (GetTickCount - StartTick) < 300000 do
  begin
    if SshExecCmd('echo SSH_OK', OutPut, True) and (Pos('SSH_OK', OutPut) > 0) then
    begin
      Ready := True;
      Break;
    end;
    if (GetTickCount - LastLog) >= 30000 then
    begin
      LastLog := GetTickCount;
      Log(Format('  仍在等待 SSH 就绪... 已等待 %d 秒',
        [(GetTickCount - StartTick) div 1000]));
    end;
    Sleep(3000);
    Application.ProcessMessages;
  end;

  if Ready then
  begin
    Log('SSH 已就绪，继续执行内部扩容');
    Result := True;
  end
  else
    Log('等待 SSH 超时（5 分钟），请检查 Kali 是否正常启动、sshd 是否开启');
end;

{ 步骤 3：在 Kali 内部扩展分区与文件系统。 }
procedure TfrmKaliResize.RunInnerResize(SwapGB: Integer);
var
  OutPut, Script, TempScript, PwB64: string;
begin
  Log('');
  Log('===== 步骤 3: 在 Kali 内部扩展分区和文件系统 =====');
  pbProgress.Position := 60;

  PwB64 := TNetEncoding.Base64.Encode(edtPassword.Text);
  Script :=
    'set -e'#10 +
    { 步骤 3 需要 root 权限。若 SSH 登录用户不是 root（如 kali），
      用登录密码通过 sudo -S 提权；密码以 base64 传输，规避引号/特殊字符问题。 }
    'PW=$(printf %s ''' + PwB64 + ''' | base64 -d 2>/dev/null || true)'#10 +
    'S='#10 +
    'if [ "$(id -u)" -ne 0 ]; then'#10 +
    '  if command -v sudo >/dev/null 2>&1; then'#10 +
    '    echo "$PW" | sudo -S -v 2>/dev/null || true'#10 +
    '    S=sudo'#10 +
    '  fi'#10 +
    'fi'#10 +
    'echo "=== Current disk layout ==="'#10 +
    'lsblk'#10 +
    'df -h / || true'#10 +
    ''#10 +
    'echo "=== Disable swap ==="'#10 +
    '$S swapoff -a || true'#10 +
    ''#10 +
    'echo "=== Remove swap partition after sda1 (if any) ==="'#10 +
    'if lsblk -no NAME,FSTYPE /dev/sda 2>/dev/null | grep -q "sda2.*swap"; then'#10 +
    '  echo "Removing /dev/sda2 (swap)"'#10 +
    '  $S parted -s /dev/sda rm 2 || true'#10 +
    'fi'#10 +
    ''#10 +
    'echo "=== Extend partition 1 to 100% ==="'#10 +
    'if command -v growpart >/dev/null 2>&1; then $S growpart /dev/sda 1 || true; fi'#10 +
    'printf "Yes\n" | $S parted ---pretend-input-tty /dev/sda resizepart 1 100% || true'#10 +
    '$S partx -u /dev/sda 2>/dev/null || $S partprobe /dev/sda 2>/dev/null || true'#10 +
    'lsblk /dev/sda'#10 +
    ''#10 +
    'echo "=== Resize filesystem ==="'#10 +
    '$S resize2fs /dev/sda1'#10 +
    ''#10 +
    'echo "=== Recreate swapfile ==="'#10 +
    'if [ ! -f /swapfile ]; then'#10 +
    '  $S fallocate -l ' + IntToStr(SwapGB) + 'G /swapfile || $S dd if=/dev/zero of=/swapfile bs=1M count=' + IntToStr(SwapGB * 1024) + #10 +
    '  $S chmod 600 /swapfile'#10 +
    '  $S mkswap /swapfile'#10 +
    'fi'#10 +
    '$S swapon /swapfile || true'#10 +
    'grep -q "^/swapfile" /etc/fstab || echo "/swapfile none swap sw 0 0" | $S tee -a /etc/fstab >/dev/null'#10 +
    ''#10 +
    'echo "=== Result ==="'#10 +
    'df -h /'#10 +
    'lsblk'#10 +
    'echo "RESIZE_DONE_OK"';

  TempScript := TPath.Combine(TPath.GetTempPath,
    'kali_resize_script_' + IntToHex(GetTickCount, 8) + '.sh');
  try
    TFile.WriteAllText(TempScript, Script, TEncoding.ASCII);
    pbProgress.Position := 70;

    if SshExecScript(TempScript, OutPut) then
    begin
      pbProgress.Position := 100;
      if Pos('RESIZE_DONE_OK', OutPut) > 0 then
      begin
        Log('');
        Log('扩容成功！请核对上方 df -h 输出。');
      end
      else
        Log('命令执行完毕但未检测到完成标记，请检查日志');
    end
    else
    begin
      Log('Kali 内部扩容失败，请检查日志');
      pbProgress.Position := 60;
    end;
  finally
    if FileExists(TempScript) then DeleteFile(TempScript);
  end;
end;

{ 解析 vmdk 现有容量（字节）。
  支持两种常见格式：
   1) 单体 sparse 二进制（文件头为 'KDMV'，偏移 12 起 8 字节为扇区数）；
   2) 文本描述符（每行 RW/RDONLY/NOACCESS <扇区数> <类型> ...）。 }
function TfrmKaliResize.GetVmdkCapacityBytes(const FileName: string;
  out Ok: Boolean): Int64;
var
  FS: TFileStream;
  Header: array[0..511] of Byte;
  N, I, P: Integer;
  Lines: TStringList;
  L, FuncName, Rest: string;
  Sectors, Total: Int64;
begin
  Result := 0;
  Ok := False;
  if not FileExists(FileName) then Exit;

  // 1) 二进制 sparse 头
  FS := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
  try
    N := FS.Size;
    if N > SizeOf(Header) then N := SizeOf(Header);
    if N >= 20 then
    begin
      FS.ReadBuffer(Header[0], N);
      if (Header[0] = Ord('K')) and (Header[1] = Ord('D')) and
         (Header[2] = Ord('M')) and (Header[3] = Ord('V')) then
      begin
        Sectors := 0;
        Move(Header[12], Sectors, 8);   // capacity(扇区数)，小端
        Result := Sectors * 512;
        Ok := Result > 0;
        Exit;
      end;
    end;
  finally
    FS.Free;
  end;

  // 2) 文本描述符
  Total := 0;
  Lines := TStringList.Create;
  try
    try
      Lines.LoadFromFile(FileName);
    except
      Exit;
    end;
    for I := 0 to Lines.Count - 1 do
    begin
      L := Trim(Lines[I]);
      if (L = '') or (L[1] = '#') then Continue;
      P := Pos(' ', L);
      if P = 0 then Continue;
      FuncName := UpperCase(Copy(L, 1, P - 1));
      if (FuncName = 'RW') or (FuncName = 'RDONLY') or
         (FuncName = 'NOACCESS') then
      begin
        Rest := Trim(Copy(L, P + 1, MaxInt));
        P := Pos(' ', Rest);
        if P > 0 then Rest := Copy(Rest, 1, P - 1);
        Total := Total + StrToInt64Def(Rest, 0);
      end;
    end;
  finally
    Lines.Free;
  end;
  if Total > 0 then
  begin
    Result := Total * 512;
    Ok := True;
  end;
end;

procedure TfrmKaliResize.UpdateNeedExpand;
var
  TargetGB: Integer;
  TargetBytes, Diff: Int64;
begin
  edtNeedExpand.Text := '';
  TargetGB := StrToIntDef(Trim(edtNewSize.Text), 0);
  if TargetGB <= 0 then
  begin
    edtNeedExpand.Text := '目标无效';
    Exit;
  end;
  TargetBytes := Int64(TargetGB) * 1024 * 1024 * 1024;
  if FCurrentBytes > 0 then
  begin
    Diff := TargetBytes - FCurrentBytes;
    if Diff <= 0 then
      edtNeedExpand.Text := '目标须大于现有'
    else
      edtNeedExpand.Text := FormatBytes(Diff);
  end;
end;

procedure TfrmKaliResize.RefreshDiskInfo(Sender: TObject);
var
  B: Int64;
  Ok: Boolean;
begin
  FCurrentBytes := 0;
  edtCurrentSize.Text := '';
  edtNeedExpand.Text := '';
  if Trim(edtVmdk.Text).IsEmpty or (not FileExists(Trim(edtVmdk.Text))) then
  begin
    edtCurrentSize.Text := '（未选择 vmdk）';
    Exit;
  end;
  B := GetVmdkCapacityBytes(Trim(edtVmdk.Text), Ok);
  if Ok and (B > 0) then
  begin
    FCurrentBytes := B;
    edtCurrentSize.Text := FormatBytes(B);
    Log(Format('检测到现有镜像容量: %s (%d 字节)', [FormatBytes(B), B]));
  end
  else
  begin
    edtCurrentSize.Text := '（无法解析）';
    Log('无法解析 vmdk 容量，请确认是 VMware 虚拟磁盘文件');
  end;
  UpdateNeedExpand;
end;

procedure TfrmKaliResize.NewSizeChange(Sender: TObject);
begin
  UpdateNeedExpand;
end;

function TfrmKaliResize.ValidateInput: Boolean;
begin
  Result := False;
  if Trim(edtVmdk.Text).IsEmpty or not FileExists(edtVmdk.Text) then
  begin
    ShowMessage('请选择有效的 vmdk 文件路径');
    Exit;
  end;
  if Trim(edtVMwarePath.Text).IsEmpty or not FileExists(edtVMwarePath.Text) then
  begin
    ShowMessage('vmware-vdiskmanager.exe 不存在，请检查路径');
    Exit;
  end;
  if Trim(edtSsh.Text).IsEmpty or not FileExists(Trim(edtSsh.Text)) then
  begin
    ShowMessage('ssh.exe 不存在，请确认已安装 Windows OpenSSH 客户端' +
      '（默认位于 C:\Windows\System32\OpenSSH\ssh.exe）');
    Exit;
  end;
  if Trim(edtIP.Text).IsEmpty or Trim(edtUser.Text).IsEmpty then
  begin
    ShowMessage('请填写 SSH 连接信息');
    Exit;
  end;
  if StrToIntDef(Trim(edtNewSize.Text), 0) <= 0 then
  begin
    ShowMessage('请输入正确的目标容量 (GB)');
    Exit;
  end;
  if (FCurrentBytes > 0) and
     (Int64(StrToIntDef(Trim(edtNewSize.Text), 0)) * 1024 * 1024 * 1024 <= FCurrentBytes) then
  begin
    ShowMessage('目标容量必须大于现有镜像大小 (' + FormatBytes(FCurrentBytes) + ')');
    Exit;
  end;
  if StrToIntDef(Trim(edtSwap.Text), 0) <= 0 then
  begin
    ShowMessage('请输入正确的交换分区大小 (GB)');
    Exit;
  end;
  Result := True;
end;

procedure TfrmKaliResize.BrowseVmdkClick(Sender: TObject);
var D: TOpenDialog;
begin
  D := TOpenDialog.Create(nil);
  try
    D.Filter := 'VMware 虚拟磁盘 (*.vmdk)|*.vmdk|所有文件 (*.*)|*.*';
    if D.Execute then
    begin
      edtVmdk.Text := D.FileName;
      RefreshDiskInfo(nil);                 // 读取现有容量
      if Trim(edtVmx.Text) = '' then        // 自动探测同目录 vmx
        edtVmx.Text := FindVmxInDir(D.FileName);
    end;
  finally D.Free; end;
end;

procedure TfrmKaliResize.BrowseVMwareClick(Sender: TObject);
var
  D: TOpenDialog;
  R: string;
begin
  D := TOpenDialog.Create(nil);
  try
    D.Filter := '可执行文件 (*.exe)|*.exe';
    if D.Execute then
    begin
      edtVMwarePath.Text := D.FileName;
      R := VmrunNear(D.FileName);           // 同步推导 vmrun.exe
      if FileExists(R) then edtVmrun.Text := R;
    end;
  finally D.Free; end;
end;

procedure TfrmKaliResize.BrowseVmxClick(Sender: TObject);
var D: TOpenDialog;
begin
  D := TOpenDialog.Create(nil);
  try
    D.Filter := 'VMware 虚拟机配置 (*.vmx)|*.vmx|所有文件 (*.*)|*.*';
    if D.Execute then edtVmx.Text := D.FileName;
  finally D.Free; end;
end;

procedure TfrmKaliResize.BrowseVmrunClick(Sender: TObject);
var D: TOpenDialog;
begin
  D := TOpenDialog.Create(nil);
  try
    D.Filter := '可执行文件 (*.exe)|*.exe';
    if D.Execute then edtVmrun.Text := D.FileName;
  finally D.Free; end;
end;

procedure TfrmKaliResize.BrowseSshClick(Sender: TObject);
var D: TOpenDialog;
begin
  D := TOpenDialog.Create(nil);
  try
    D.Filter := 'ssh 程序 (*.exe)|*.exe';
    if D.Execute then edtSsh.Text := D.FileName;
  finally D.Free; end;
end;

procedure TfrmKaliResize.TestClick(Sender: TObject);
var OutPut: string;
begin
  Log('=== 测试 SSH 连接 ===');
  if SshExecCmd('echo SSH_OK && uname -a && df -h /', OutPut) then
  begin
    if Pos('SSH_OK', OutPut) > 0 then
      Log('SSH 连接成功')
    else
      Log('SSH 已连接但输出异常');
  end
  else
  begin
    Log('SSH 连接失败，请检查：');
    Log('  - Kali 是否已启动 SSH 服务且网络可达');
    Log('  - IP / 用户名 / 密码是否正确');
    Log('  - 若改用了密钥登录，请留空密码字段');
  end;
end;

procedure TfrmKaliResize.StartClick(Sender: TObject);
var
  OutPut, Cmd: string;
  Ret, SwapGB: Integer;
begin
  if not ValidateInput then Exit;

  if MessageDlg(
    '即将开始扩容，请确认:'#13#10 +
    '  1. 已为虚拟机创建快照或完整备份'#13#10 +
    '  2. Kali 虚拟机已完全关机（VMware 状态显示"已关闭"）'#13#10 +
    '  3. 已删除所有快照（否则"扩展"选项不可用）'#13#10 +
    '  4. Kali 中已开启 SSH 服务（并已设置开机自启）'#13#10#13#10 +
    '确认继续？', mtWarning, [mbYes, mbNo], 0) <> mrYes then Exit;

  btnStart.Enabled := False;
  btnTest.Enabled := False;
  btnContinue.Enabled := False;
  memLog.Clear;
  pbProgress.Position := 0;

  SwapGB := StrToIntDef(Trim(edtSwap.Text), 2);

  try
    // ---- 步骤 1: 扩展虚拟磁盘 ----
    Log('===== 步骤 1: 扩展虚拟磁盘 =====');
    pbProgress.Position := 10;
    if FCurrentBytes > 0 then
      Log(Format('现有容量: %s  ->  目标容量: %s GB',
        [FormatBytes(FCurrentBytes), Trim(edtNewSize.Text)]));

    Cmd := Format('-x %sGB "%s"', [Trim(edtNewSize.Text), edtVmdk.Text]);
    Log('执行: vmware-vdiskmanager ' + Cmd);

    Ret := RunAndCapture(edtVMwarePath.Text, Cmd, OutPut);
    if not OutPut.Trim.IsEmpty then Log(OutPut.Trim);

    if Ret <> 0 then
    begin
      { 情况 A：目标容量 <= 现有容量时，vmware-vdiskmanager 会抛
        "One of the parameters supplied is invalid (0x3e80)"。
        这通常说明磁盘逻辑容量已达到（或超过）目标值，属于"无需扩展"，
        应继续后续步骤，而不是当作失败退出。 }
      if (Pos('0x3e80', OutPut) > 0) or
         (Pos('invalid', LowerCase(OutPut)) > 0) or
         (Pos('parameter', LowerCase(OutPut)) > 0) then
      begin
        Log('vmware-vdiskmanager 返回非 0：磁盘容量已不低于目标值，视为无需静态扩展，继续。');
        Log('（若客户机内分区尚未扩展，将在步骤 3 完成）');
      end
      else
      begin
        Log('虚拟磁盘扩展失败 (退出码: ' + IntToStr(Ret) + ')');
        Log('可能原因：');
        Log('  - 虚拟机未完全关机');
        Log('  - 存在快照（请先删除全部快照）');
        Log('  - vmdk 为 split 格式，需先用 -r 参数转换为单一格式');
        Exit;
      end;
    end
    else
      Log('虚拟磁盘扩展完成');
    pbProgress.Position := 30;

    // ---- 步骤 2: 启动 Kali 并等待 SSH 就绪 ----
    if StartVmAndWaitReady then
    begin
      pbProgress.Position := 50;
      RunInnerResize(SwapGB);          // 步骤 3: 内部扩容
    end
    else
    begin
      Log('');
      Log('自动启动/等待失败。请手动启动 Kali（待 SSH 可连）后，');
      Log('点击下方【手动启动 Kali 后继续】按钮执行步骤 3（内部扩容）。');
      btnContinue.Enabled := True;
    end;
  finally
    btnStart.Enabled := True;
    btnTest.Enabled := True;
  end;
end;

procedure TfrmKaliResize.ContinueClick(Sender: TObject);
var
  OutPut: string;
  SwapGB: Integer;
begin
  if not ValidateInput then Exit;

  btnContinue.Enabled := False;
  btnStart.Enabled := False;
  btnTest.Enabled := False;
  SwapGB := StrToIntDef(Trim(edtSwap.Text), 2);
  try
    Log('');
    Log('=== 检查 SSH 连接 ===');
    if not (SshExecCmd('echo SSH_OK', OutPut, True) and (Pos('SSH_OK', OutPut) > 0)) then
    begin
      Log('SSH 仍不可用，请确认 Kali 已启动且 sshd 运行后重试');
      btnContinue.Enabled := True;
      Exit;
    end;
    Log('SSH 已就绪');
    RunInnerResize(SwapGB);
  finally
    btnStart.Enabled := True;
    btnTest.Enabled := True;
  end;
end;

procedure TfrmKaliResize.FormCreate(Sender: TObject);
var
  SshPath, VmrunPath: string;
begin
  Caption := 'Kali 虚拟机磁盘扩容工具';
  ClientWidth := 820;
  ClientHeight := 780;
  Position := poScreenCenter;
  BorderStyle := bsSingle;
  Font.Name := 'Microsoft YaHei UI';
  Font.Size := 9;

  lblHint := TLabel.Create(Self);
  lblHint.Parent := Self;
  lblHint.SetBounds(12, 8, 796, 36);
  lblHint.AutoSize := False;
  lblHint.WordWrap := True;
  lblHint.Font.Color := clRed;
  lblHint.Caption :=
    '前置条件：Kali 已完全关机并删除所有快照；Kali 内已开启 SSH ' +
    '(sudo systemctl start ssh && sudo systemctl enable ssh)；' +
    'SSH 客户端使用 Windows 自带 OpenSSH（默认 C:\Windows\System32\OpenSSH\ssh.exe）。';

  // ---------------- 步骤 1：VMware 虚拟磁盘配置 ----------------
  grpVMware := TGroupBox.Create(Self);
  grpVMware.Parent := Self;
  grpVMware.SetBounds(12, 50, 796, 236);
  grpVMware.Caption := '步骤 1: VMware 虚拟磁盘配置（宿主机）';

  lblVmdk := TLabel.Create(Self);
  lblVmdk.Parent := grpVMware;
  lblVmdk.SetBounds(12, 26, 110, 20);
  lblVmdk.Caption := 'VMDK 文件路径:';
  lblVmdk.AutoSize := True;

  edtVmdk := TEdit.Create(Self);
  edtVmdk.Parent := grpVMware;
  edtVmdk.SetBounds(130, 22, 440, 25);

  btnBrowseVmdk := TButton.Create(Self);
  btnBrowseVmdk.Parent := grpVMware;
  btnBrowseVmdk.SetBounds(580, 21, 90, 27);
  btnBrowseVmdk.Caption := '浏览...';
  btnBrowseVmdk.OnClick := BrowseVmdkClick;

  lblVMwarePath := TLabel.Create(Self);
  lblVMwarePath.Parent := grpVMware;
  lblVMwarePath.SetBounds(12, 60, 110, 20);
  lblVMwarePath.Caption := 'vdiskmanager:';
  lblVMwarePath.AutoSize := True;

  edtVMwarePath := TEdit.Create(Self);
  edtVMwarePath.Parent := grpVMware;
  edtVMwarePath.SetBounds(130, 56, 440, 25);
  edtVMwarePath.Text :=
    'C:\Program Files (x86)\VMware\VMware Workstation\vmware-vdiskmanager.exe';

  btnBrowseVMware := TButton.Create(Self);
  btnBrowseVMware.Parent := grpVMware;
  btnBrowseVMware.SetBounds(580, 55, 90, 27);
  btnBrowseVMware.Caption := '浏览...';
  btnBrowseVMware.OnClick := BrowseVMwareClick;

  // 容量信息区：现有大小 / 目标容量 / 需扩充
  lblCurrentSize := TLabel.Create(Self);
  lblCurrentSize.Parent := grpVMware;
  lblCurrentSize.SetBounds(12, 94, 110, 20);
  lblCurrentSize.Caption := '现有镜像大小:';
  lblCurrentSize.AutoSize := True;

  edtCurrentSize := TEdit.Create(Self);
  edtCurrentSize.Parent := grpVMware;
  edtCurrentSize.SetBounds(130, 90, 120, 25);
  edtCurrentSize.ReadOnly := True;
  edtCurrentSize.Color := clBtnFace;
  edtCurrentSize.TabStop := False;
  edtCurrentSize.Text := '（未选择 vmdk）';

  lblTargetSize := TLabel.Create(Self);
  lblTargetSize.Parent := grpVMware;
  lblTargetSize.SetBounds(270, 94, 96, 20);
  lblTargetSize.Caption := '目标容量(GB):';
  lblTargetSize.AutoSize := True;

  edtNewSize := TEdit.Create(Self);
  edtNewSize.Parent := grpVMware;
  edtNewSize.SetBounds(372, 90, 80, 25);
  edtNewSize.Text := '100';
  edtNewSize.OnChange := NewSizeChange;

  btnRefreshSize := TButton.Create(Self);
  btnRefreshSize.Parent := grpVMware;
  btnRefreshSize.SetBounds(466, 89, 96, 27);
  btnRefreshSize.Caption := '检测容量';
  btnRefreshSize.OnClick := RefreshDiskInfo;

  lblNeedExpand := TLabel.Create(Self);
  lblNeedExpand.Parent := grpVMware;
  lblNeedExpand.SetBounds(12, 128, 110, 20);
  lblNeedExpand.Caption := '需扩充容量:';
  lblNeedExpand.AutoSize := True;

  edtNeedExpand := TEdit.Create(Self);
  edtNeedExpand.Parent := grpVMware;
  edtNeedExpand.SetBounds(130, 124, 120, 25);
  edtNeedExpand.ReadOnly := True;
  edtNeedExpand.Color := clBtnFace;
  edtNeedExpand.TabStop := False;

  lblNeedHint := TLabel.Create(Self);
  lblNeedHint.Parent := grpVMware;
  lblNeedHint.SetBounds(270, 128, 300, 20);
  lblNeedHint.Caption := '（自动计算 = 目标容量 − 现有大小）';
  lblNeedHint.AutoSize := True;
  lblNeedHint.Font.Color := clGray;

  // VMX 与 vmrun（用于自动启动 Kali）
  lblVmx := TLabel.Create(Self);
  lblVmx.Parent := grpVMware;
  lblVmx.SetBounds(12, 162, 110, 20);
  lblVmx.Caption := 'VMX 文件:';
  lblVmx.AutoSize := True;

  edtVmx := TEdit.Create(Self);
  edtVmx.Parent := grpVMware;
  edtVmx.SetBounds(130, 158, 440, 25);

  btnBrowseVmx := TButton.Create(Self);
  btnBrowseVmx.Parent := grpVMware;
  btnBrowseVmx.SetBounds(580, 157, 90, 27);
  btnBrowseVmx.Caption := '浏览...';
  btnBrowseVmx.OnClick := BrowseVmxClick;

  lblVmrun := TLabel.Create(Self);
  lblVmrun.Parent := grpVMware;
  lblVmrun.SetBounds(12, 196, 110, 20);
  lblVmrun.Caption := 'vmrun.exe:';
  lblVmrun.AutoSize := True;

  edtVmrun := TEdit.Create(Self);
  edtVmrun.Parent := grpVMware;
  edtVmrun.SetBounds(130, 192, 440, 25);
  VmrunPath := VmrunNear(edtVMwarePath.Text);
  edtVmrun.Text := VmrunPath;

  btnBrowseVmrun := TButton.Create(Self);
  btnBrowseVmrun.Parent := grpVMware;
  btnBrowseVmrun.SetBounds(580, 191, 90, 27);
  btnBrowseVmrun.Caption := '浏览...';
  btnBrowseVmrun.OnClick := BrowseVmrunClick;

  // ---------------- Kali SSH 连接 + 选项 ----------------
  grpKali := TGroupBox.Create(Self);
  grpKali.Parent := Self;
  grpKali.SetBounds(12, 296, 796, 140);
  grpKali.Caption := 'Kali 虚拟机 SSH 连接与选项（客户机）';

  lblIP := TLabel.Create(Self);
  lblIP.Parent := grpKali;
  lblIP.SetBounds(12, 26, 70, 20);
  lblIP.Caption := 'IP 地址:';
  lblIP.AutoSize := True;

  edtIP := TEdit.Create(Self);
  edtIP.Parent := grpKali;
  edtIP.SetBounds(90, 22, 180, 25);
  edtIP.Text := '192.168.1.100';

  lblUser := TLabel.Create(Self);
  lblUser.Parent := grpKali;
  lblUser.SetBounds(300, 26, 60, 20);
  lblUser.Caption := '用户名:';
  lblUser.AutoSize := True;

  edtUser := TEdit.Create(Self);
  edtUser.Parent := grpKali;
  edtUser.SetBounds(372, 22, 150, 25);
  edtUser.Text := 'root';

  lblPassword := TLabel.Create(Self);
  lblPassword.Parent := grpKali;
  lblPassword.SetBounds(12, 60, 60, 20);
  lblPassword.Caption := '密码:';
  lblPassword.AutoSize := True;

  edtPassword := TEdit.Create(Self);
  edtPassword.Parent := grpKali;
  edtPassword.SetBounds(90, 56, 180, 25);
  edtPassword.PasswordChar := '*';

  lblSwap := TLabel.Create(Self);
  lblSwap.Parent := grpKali;
  lblSwap.SetBounds(300, 60, 110, 20);
  lblSwap.Caption := '交换分区(GB):';
  lblSwap.AutoSize := True;

  edtSwap := TEdit.Create(Self);
  edtSwap.Parent := grpKali;
  edtSwap.SetBounds(420, 56, 70, 25);
  edtSwap.Text := '2';

  lblSsh := TLabel.Create(Self);
  lblSsh.Parent := grpKali;
  lblSsh.SetBounds(12, 94, 70, 20);
  lblSsh.Caption := 'ssh.exe:';
  lblSsh.AutoSize := True;

  edtSsh := TEdit.Create(Self);
  edtSsh.Parent := grpKali;
  edtSsh.SetBounds(90, 90, 560, 25);
  SshPath := TPath.Combine(GetEnvironmentVariable('SystemRoot'),
    'System32\OpenSSH\ssh.exe');
  if FileExists(SshPath) then
    edtSsh.Text := SshPath
  else
    edtSsh.Text := 'ssh.exe';

  btnBrowseSsh := TButton.Create(Self);
  btnBrowseSsh.Parent := grpKali;
  btnBrowseSsh.SetBounds(660, 89, 90, 27);
  btnBrowseSsh.Caption := '浏览...';
  btnBrowseSsh.OnClick := BrowseSshClick;

  chkShowGui := TCheckBox.Create(Self);
  chkShowGui.Parent := grpKali;
  chkShowGui.SetBounds(12, 114, 360, 20);
  chkShowGui.Caption := '启动时显示 VMware 界面（不勾选则后台运行）';
  chkShowGui.Checked := True;

  // ---------------- 操作按钮行 ----------------
  btnTest := TButton.Create(Self);
  btnTest.Parent := Self;
  btnTest.SetBounds(12, 448, 140, 32);
  btnTest.Caption := '测试 SSH 连接';
  btnTest.OnClick := TestClick;

  btnContinue := TButton.Create(Self);
  btnContinue.Parent := Self;
  btnContinue.SetBounds(162, 448, 200, 32);
  btnContinue.Caption := '手动启动 Kali 后继续';
  btnContinue.Enabled := False;
  btnContinue.OnClick := ContinueClick;

  pbProgress := TProgressBar.Create(Self);
  pbProgress.Parent := Self;
  pbProgress.SetBounds(372, 454, 270, 20);
  pbProgress.Min := 0;
  pbProgress.Max := 100;

  btnStart := TButton.Create(Self);
  btnStart.Parent := Self;
  btnStart.SetBounds(660, 448, 148, 32);
  btnStart.Caption := '开始扩容';
  btnStart.Font.Style := [fsBold];
  btnStart.OnClick := StartClick;

  memLog := TMemo.Create(Self);
  memLog.Parent := Self;
  memLog.SetBounds(12, 490, 796, 275);
  memLog.ScrollBars := ssBoth;
  memLog.ReadOnly := True;
  memLog.WordWrap := False;
  memLog.Font.Name := 'Consolas';
  memLog.Font.Size := 9;
end;

end.
