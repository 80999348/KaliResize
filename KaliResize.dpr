program KaliResize;

uses
  Winapi.Windows, System.SysUtils, System.IOUtils,
  Vcl.Forms,

  KaliResizeUnit in 'KaliResizeUnit.pas' {frmKaliResize};

{$R *.res}

{ 当被 ssh.exe 作为 askpass 程序调用时（环境变量 KALI_SSH_ASKPASS
  指向含密码的临时文件），把密码写到标准输出后立即退出，不显示 GUI。
  正常双击启动时该环境变量不存在，继续进入下面的 GUI 流程。 }
procedure HandleAskPassIfNeeded;
var
  PwFile, Pw: string;
  H: THandle;
  Buf: TBytes;
  Written: DWORD;
begin
  PwFile := GetEnvironmentVariable('KALI_SSH_ASKPASS');
  if PwFile = '' then Exit;

  Pw := '';
  if FileExists(PwFile) then
    Pw := TFile.ReadAllText(PwFile, TEncoding.Default);
  Pw := Pw.TrimRight([#13, #10]);

  H := GetStdHandle(DWORD(-11));   // STD_OUTPUT_HANDLE
  Buf := TEncoding.Default.GetBytes(Pw + sLineBreak);
  if Length(Buf) > 0 then
    WriteFile(H, Buf[0], Length(Buf), Written, nil);
  Halt(0);
end;

begin
  HandleAskPassIfNeeded;
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TfrmKaliResize, frmKaliResize);
  Application.Run;
end.
