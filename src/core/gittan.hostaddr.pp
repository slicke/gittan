unit gittan.hostaddr;

{** Which network a host's name leads to: an address a stranger wrote may
  have a name that looks public and stands for the user's own router.
  The names are looked up as the system does (getaddrinfo), which waits
  for the network, so this is for a job's thread. No LCL. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  {** Asked every quarter second while a name is looked up: True gives it
    up. }
  THostAddrCancel = function: boolean of object;

  {** What LeadsInside found: the name stands for public addresses alone,
    or has none here (as behind a proxy that looks names up itself); one
    of them is private; or there was no answer in time. }
  THostNetwork = (hnPublic, hnPrivate, hnNoAnswer);

{** Whether the address ABytes, the 4 of an IPv4 or the 16 of an IPv6 one,
  is no public server's: this machine, a private or a local network, the
  shared one of a carrier or a VPN (100.64.0.0/10), multicast and what is
  reserved; also an IPv4 one written as an IPv6 one. }
function PrivateAddress(const ABytes: array of byte): boolean;

{** Looks AHost up and says where its addresses are. Waits at most
  ATimeoutMs, or until ACancel answers True. }
function HostNetwork(const AHost: string; ATimeoutMs: integer;
  ACancel: THostAddrCancel = nil): THostNetwork;

implementation

{$IFDEF WINDOWS}
uses
  Windows;
{$ENDIF}

const
  {$IF DEFINED(WINDOWS)}
  NetLib = 'ws2_32.dll';
  {$ELSEIF DEFINED(HAIKU)}
  NetLib = 'network';
  {$ELSE}
  NetLib = 'c';
  {$ENDIF}
  { Haiku numbers the families its own way. }
  AF_INET = {$IFDEF HAIKU}1{$ELSE}2{$ENDIF};

type
  PAddrInfo = ^TAddrInfo;
  { struct addrinfo: Linux has the address before the name. }
  TAddrInfo = record
    Flags, Family, SockType, Protocol: longint;
    {$IFDEF WINDOWS}
    AddrLen: PtrUInt;
    {$ELSE}
    AddrLen: longword;
    {$ENDIF}
    {$IFDEF LINUX}
    Addr: PByte;
    CanonName: PChar;
    {$ELSE}
    CanonName: PChar;
    Addr: PByte;
    {$ENDIF}
    Next: PAddrInfo;
  end;

{$PACKRECORDS C}
function getaddrinfo(ANode, AService: PChar; AHints: PAddrInfo;
  out AResult: PAddrInfo): longint;
  {$IFDEF WINDOWS}stdcall{$ELSE}cdecl{$ENDIF}; external NetLib name 'getaddrinfo';
procedure freeaddrinfo(AInfo: PAddrInfo);
  {$IFDEF WINDOWS}stdcall{$ELSE}cdecl{$ENDIF}; external NetLib name 'freeaddrinfo';
{$IFDEF WINDOWS}
function WSAStartup(AVersion: word; AData: Pointer): longint; stdcall;
  external NetLib name 'WSAStartup';
{$ENDIF}

function PrivateAddress(const ABytes: array of byte): boolean;

  function Private4(a, b, c: byte): boolean;
  begin
    Result := (a in [0, 10, 127]) or (a >= 224) or
      (a = 100) and (b and $C0 = 64) or
      (a = 169) and (b = 254) or
      (a = 172) and (b and $F0 = 16) or
      (a = 192) and (b = 168) or
      { Where networks are measured. }
      (a = 198) and (b and $FE = 18) or
      (a = 192) and (b = 0) and (c = 0);
  end;

var
  i, Zeros: integer;
begin
  if Length(ABytes) = 4 then
    Exit(Private4(ABytes[0], ABytes[1], ABytes[2]));
  if Length(ABytes) <> 16 then
    Exit(True);
  Zeros := 0;
  while (Zeros < 16) and (ABytes[Zeros] = 0) do
    Inc(Zeros);
  { ::, ::1, ::a.b.c.d and ::ffff:a.b.c.d. }
  if Zeros >= 12 then
    Exit(True);
  if (Zeros = 10) and (ABytes[10] = $FF) and (ABytes[11] = $FF) then
    Exit(Private4(ABytes[12], ABytes[13], ABytes[14]));
  { 64:ff9b::a.b.c.d, which a network without IPv4 gives. }
  if (ABytes[0] = 0) and (ABytes[1] = $64) and (ABytes[2] = $FF) and (ABytes[3] = $9B) then
  begin
    for i := 4 to 11 do
      if ABytes[i] <> 0 then
        Exit(True);
    Exit(Private4(ABytes[12], ABytes[13], ABytes[14]));
  end;
  { 2002:a.b.c.d::, 6to4. }
  if (ABytes[0] = $20) and (ABytes[1] = 2) then
    Exit(Private4(ABytes[2], ABytes[3], ABytes[4]));
  { Public ones are in 2000::/3: not fc00::/7, fe80::/10 or ff00::/8. }
  Result := ABytes[0] and $E0 <> $20;
end;

type
  { A lookup cannot be given up: the thread is left to end on its own
    then, and to free itself. The lock keeps it and the caller from both
    doing it. }
  THostLookup = class(TThread)
  private
    FHost: string;
    FFound: THostNetwork;
    FLock: TRTLCriticalSection;
    FEnded, FAbandoned: boolean;
  protected
    procedure Execute; override;
  public
    Done: PRTLEvent;
    constructor Create(const AHost: string);
    destructor Destroy; override;
    function Ended: boolean;
    { True when it had ended already: the caller frees it. }
    function Abandon: boolean;
    property Found: THostNetwork read FFound;
  end;

constructor THostLookup.Create(const AHost: string);
begin
  inherited Create(True);
  FHost := AHost;
  UniqueString(FHost);
  FFound := hnPublic;
  InitCriticalSection(FLock);
  Done := RTLEventCreate;
end;

destructor THostLookup.Destroy;
begin
  inherited Destroy;
  RTLEventDestroy(Done);
  DoneCriticalSection(FLock);
end;

procedure THostLookup.Execute;
var
  First, Info: PAddrInfo;
  Four: array[0..3] of byte;
  Six: array[0..15] of byte;
begin
  First := nil;
  if getaddrinfo(PChar(FHost), nil, nil, First) = 0 then
  begin
    Info := First;
    while Info <> nil do
    begin
      { The address stands after the family and the port, in an IPv6 one
        after the flow too. }
      if Info^.Addr <> nil then
        if Info^.Family = AF_INET then
        begin
          Move(Info^.Addr[4], Four, SizeOf(Four));
          if PrivateAddress(Four) then
            FFound := hnPrivate;
        end
        else if Info^.AddrLen >= 24 then
        begin
          Move(Info^.Addr[8], Six, SizeOf(Six));
          if PrivateAddress(Six) then
            FFound := hnPrivate;
        end;
      Info := Info^.Next;
    end;
    if First <> nil then
      freeaddrinfo(First);
  end;
  EnterCriticalSection(FLock);
  try
    FEnded := True;
    FreeOnTerminate := FAbandoned;
  finally
    LeaveCriticalSection(FLock);
  end;
  RTLEventSetEvent(Done);
end;

function THostLookup.Ended: boolean;
begin
  EnterCriticalSection(FLock);
  try
    Result := FEnded;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

function THostLookup.Abandon: boolean;
begin
  EnterCriticalSection(FLock);
  try
    Result := FEnded;
    FAbandoned := not FEnded;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

function HostNetwork(const AHost: string; ATimeoutMs: integer;
  ACancel: THostAddrCancel): THostNetwork;
var
  Lookup: THostLookup;
  Deadline: QWord;
begin
  Deadline := GetTickCount64 + QWord(ATimeoutMs);
  Lookup := THostLookup.Create(AHost);
  Lookup.Start;
  while not Lookup.Ended do
  begin
    RTLEventWaitFor(Lookup.Done, 250);
    if Lookup.Ended then
      Break;
    if ((GetTickCount64 >= Deadline) or Assigned(ACancel) and ACancel()) and
      not Lookup.Abandon then
      Exit(hnNoAnswer);
  end;
  Result := Lookup.Found;
  Lookup.Free;
end;

{$IFDEF WINDOWS}
var
  { WSADATA, which is under 500 bytes. }
  Startup: array[0..1023] of byte;

initialization
  WSAStartup($0202, @Startup);
{$ENDIF}
end.
