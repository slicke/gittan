unit gittan.authorpictures;

{** The pictures of commit authors, for the commit graph: where an
  author's picture is asked for by their email (AuthorPictureUrl), and a
  job that fetches the pictures of a list of addresses
  (TGittanAuthorPictureJob). A GitHub noreply address
  (12345+login@users.noreply.github.com, or login@users.noreply.
  github.com before 2017) names the account, so its picture comes from
  GitHub; any other address is looked up on Gravatar by the SHA-256 of
  the address trimmed and in lower case, with d=404 so an address
  without a picture answers 404 instead of a made-up one. The answers
  are kept on disk (AuthorPictureCacheDir) a week, an address without a
  picture (a 404) as an empty file, so the graph asks again at most once
  a week for each; any other answer (no network, a server's trouble, a
  rate limit, a page that is no picture) is not kept, and Answered says
  so, for the graph to ask again later. No LCL; tested in
  tests/testauthorpictures.pp. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.job;

const
  {** The side of the picture asked for, in pixels: the graph's disc at
    twice its size, for a Retina screen. }
  AuthorPictureSide = 48;
  {** Days a picture, or the word that there is none, is kept. }
  AuthorPictureDays = 7;
  {** The most pictures one job asks for. }
  MaxAuthorPictures = 200;

{** Where the picture of AEmail is asked for, ASide pixels a side: GitHub
  for a GitHub noreply address, else Gravatar; '' for an address that is
  none. }
function AuthorPictureUrl(const AEmail: string; ASide: integer = AuthorPictureSide): string;

{** The folder the pictures are kept in: ~/Library/Caches/Gittan/avatars
  on macOS, $XDG_CACHE_HOME/Gittan/avatars (~/.cache) elsewhere,
  %LOCALAPPDATA%\Gittan\avatars on Windows. }
function AuthorPictureCacheDir: string;

type
  {** Fetches the pictures of Emails, each from the disk while it is
    fresh, else from its URL, which is then kept. Pictures holds the
    bytes for each address in Emails' order, '' for one without a
    picture or whose request failed; Answered whether the address got an
    answer (a picture, or the word that there is none), False for a
    failed request, worth asking again. }
  TGittanAuthorPictureJob = class(TGittanJob)
  private
    FEmails, FPictures: TStringArray;
    FAnswered: array of boolean;
    FCacheDir: string;
    function Cancelled: boolean;
    function Fetch(const AEmail: string; out AAnswered: boolean): string;
    function GetAnswered(AIndex: integer): boolean;
  protected
    procedure Execute; override;
  public
    {** At most MaxAuthorPictures of AEmails; ACacheDir '' for
      AuthorPictureCacheDir (a test gives its own). }
    constructor Create(const AEmails: TStringArray; const ACacheDir: string = '');
    property Emails: TStringArray read FEmails;
    property Pictures: TStringArray read FPictures;
    property Answered[AIndex: integer]: boolean read GetAnswered;
  end;

implementation

uses
  DateUtils, gittan.sha256, gittan.http, gittan.forge, gittan.git;

const
  NoreplyDomain = '@users.noreply.github.com';
  MaxPictureBytes = 1024 * 1024;

var
  { Numbers the files written beside their place (WriteBytes). }
  PartCount: longint = 0;

function AuthorPictureUrl(const AEmail: string; ASide: integer): string;
var
  Email, User, Id: string;
  Plus, At, i: integer;
begin
  Result := '';
  Email := LowerCase(Trim(AEmail));
  At := Pos('@', Email);
  if (At <= 1) or (At = Length(Email)) then
    Exit;
  if (Length(Email) > Length(NoreplyDomain)) and
    (Copy(Email, Length(Email) - Length(NoreplyDomain) + 1, MaxInt) = NoreplyDomain) then
  begin
    User := Copy(Email, 1, At - 1);
    Plus := Pos('+', User);
    Id := Copy(User, 1, Plus - 1);
    if Plus > 1 then
    begin
      for i := 1 to Length(Id) do
        if not (Id[i] in ['0'..'9']) then
          Exit;
      Exit(Format('https://avatars.githubusercontent.com/u/%s?s=%d&v=4', [Id, ASide]));
    end;
    { A login is letters, digits and single dashes. }
    for i := 1 to Length(User) do
      if not (User[i] in ['a'..'z', '0'..'9', '-']) then
        Exit;
    Exit(Format('https://github.com/%s.png?size=%d', [User, ASide]));
  end;
  Result := Format('https://gravatar.com/avatar/%s?s=%d&d=404',
    [LowerCase(SHA256Print(SHA256String(Email))), ASide]);
end;

function AuthorPictureCacheDir: string;
var
  Base: string;
begin
  {$IFDEF DARWIN}
  Base := IncludeTrailingPathDelimiter(GetUserDir) + 'Library/Caches';
  {$ELSE}
  {$IFDEF WINDOWS}
  Base := EnvironmentVariable('LOCALAPPDATA');
  if Base = '' then
    Base := EnvironmentVariable('APPDATA');
  {$ELSE}
  Base := EnvironmentVariable('XDG_CACHE_HOME');
  if Base = '' then
    Base := IncludeTrailingPathDelimiter(GetUserDir) + '.cache';
  {$ENDIF}
  {$ENDIF}
  if Base = '' then
    Base := GetTempDir;
  Result := IncludeTrailingPathDelimiter(Base) + 'Gittan' + PathDelim + 'avatars' + PathDelim;
end;

function ReadBytes(const AFileName: string; out ABytes: string): boolean;
var
  Stream: TFileStream;
begin
  ABytes := '';
  try
    Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
    try
      if Stream.Size > MaxPictureBytes then
        Exit(False);
      SetLength(ABytes, Stream.Size);
      if Stream.Size > 0 then
        Stream.ReadBuffer(ABytes[1], Stream.Size);
      Result := True;
    finally
      Stream.Free;
    end;
  except
    Result := False;
  end;
end;

{ Written beside its place and renamed onto it, so a job that reads it
  meanwhile never sees half a picture. }
procedure WriteBytes(const AFileName, ABytes: string);
var
  Stream: TFileStream;
  Temp: string;
begin
  { Two tabs may write the same picture at once. }
  Temp := AFileName + '.' + IntToStr(GetProcessID) + '-' +
    IntToStr(InterLockedIncrement(PartCount)) + '.part';
  try
    Stream := TFileStream.Create(Temp, fmCreate);
    try
      if ABytes <> '' then
        Stream.WriteBuffer(ABytes[1], Length(ABytes));
    finally
      Stream.Free;
    end;
    if not RenameFile(Temp, AFileName) then
    begin
      DeleteFile(AFileName);
      if not RenameFile(Temp, AFileName) then
        DeleteFile(Temp);
    end;
  except
    DeleteFile(Temp);
  end;
end;

{ TGittanAuthorPictureJob }

constructor TGittanAuthorPictureJob.Create(const AEmails: TStringArray; const ACacheDir: string);
begin
  inherited Create(True);
  FEmails := Copy(AEmails, 0, MaxAuthorPictures);
  SetLength(FPictures, Length(FEmails));
  SetLength(FAnswered, Length(FEmails));
  if ACacheDir = '' then
    FCacheDir := AuthorPictureCacheDir
  else
    FCacheDir := IncludeTrailingPathDelimiter(ACacheDir);
end;

function TGittanAuthorPictureJob.Cancelled: boolean;
begin
  Result := Terminated;
end;

{ The file is named by the URL's hash, so a picture asked at another
  size is another file, and the address is not in the name. }
function TGittanAuthorPictureJob.Fetch(const AEmail: string; out AAnswered: boolean): string;
var
  Url, FileName: string;
  Age: TDateTime;
  Response: TGittanHttpResponse;
begin
  Result := '';
  AAnswered := True;
  Url := AuthorPictureUrl(AEmail);
  if Url = '' then
    Exit;
  FileName := FCacheDir + LowerCase(SHA256Print(SHA256String(Url)));
  if FileAge(FileName, Age) and (DaysBetween(Now, Age) < AuthorPictureDays) and
    ReadBytes(FileName, Result) then
  begin
    if not PictureFits(Result) then
      Result := '';
    Exit;
  end;
  Response := HttpGet(Url, [], 15, @Cancelled);
  { A picture, or a 404 for an address without one, is kept; anything
    else (no answer, the server's trouble, a rate limit, a proxy's page)
    is asked again next time. }
  if Terminated then
    AAnswered := False
  else if HttpOk(Response) and (Length(Response.Body) <= MaxPictureBytes) and
    PictureFits(Response.Body) then
    Result := Response.Body
  else
    AAnswered := Response.Status = 404;
  if AAnswered and ForceDirectories(FCacheDir) then
    WriteBytes(FileName, Result);
end;

function TGittanAuthorPictureJob.GetAnswered(AIndex: integer): boolean;
begin
  Result := (AIndex >= 0) and (AIndex <= High(FAnswered)) and FAnswered[AIndex];
end;

procedure TGittanAuthorPictureJob.Execute;
var
  i: integer;
begin
  for i := 0 to High(FEmails) do
  begin
    if Terminated then
      Exit;
    FPictures[i] := Fetch(FEmails[i], FAnswered[i]);
  end;
  Done;
end;

end.
