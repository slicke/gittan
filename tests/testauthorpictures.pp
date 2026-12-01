unit testauthorpictures;

{** Tests of gittan.authorpictures: where an author's picture is asked
  for, and the job reading a fresh picture from the disk without asking
  anyone. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, gittan.authorpictures;

type
  TAuthorPicturesTest = class(TTestCase)
  published
    procedure TestUrl;
    procedure TestCached;
  end;

implementation

uses
  gittan.sha256;

procedure TAuthorPicturesTest.TestUrl;
begin
  AssertEquals('GitHub by id', 'https://avatars.githubusercontent.com/u/12345?s=48&v=4',
    AuthorPictureUrl('12345+octo-cat@users.noreply.github.com'));
  AssertEquals('GitHub by login, the old form', 'https://github.com/octo-cat.png?size=48',
    AuthorPictureUrl('Octo-Cat@users.noreply.github.com'));
  AssertEquals('no id', '', AuthorPictureUrl('12a+x@users.noreply.github.com'));
  AssertEquals('Gravatar, trimmed and in lower case',
    'https://gravatar.com/avatar/71d4f55f72fa128dfb468a1a3901507c804b74316488744d769d7f4b16696476?s=48&d=404',
    AuthorPictureUrl(' Ann@Example.com '));
  AssertEquals('the size', 'https://avatars.githubusercontent.com/u/7?s=96&v=4',
    AuthorPictureUrl('7+a@users.noreply.github.com', 96));
  AssertEquals('none', '', AuthorPictureUrl(''));
  AssertEquals('no domain', '', AuthorPictureUrl('ann@'));
  AssertEquals('no user', '', AuthorPictureUrl('@example.com'));
end;

{ A picture and a "none" kept on disk are taken from there; an address
  that is none asks nothing. }
procedure TAuthorPicturesTest.TestCached;
var
  Dir, Png: string;
  Job: TGittanAuthorPictureJob;

  procedure Keep(const AEmail, ABytes: string);
  var
    S: TFileStream;
  begin
    S := TFileStream.Create(Dir + LowerCase(SHA256Print(SHA256String(AuthorPictureUrl(AEmail)))),
      fmCreate);
    try
      if ABytes <> '' then
        S.WriteBuffer(ABytes[1], Length(ABytes));
    finally
      S.Free;
    end;
  end;

begin
  Dir := IncludeTrailingPathDelimiter(GetTempDir) + 'gittan-pictures-' + IntToStr(GetProcessID) +
    PathDelim;
  ForceDirectories(Dir);
  Png := #137'PNG'#13#10#26#10#0#0#0#13'IHDR'#0#0#0#48#0#0#0#48#8#6#0#0#0;
  Keep('ann@example.com', Png);
  Keep('7+bo@users.noreply.github.com', '');
  Job := TGittanAuthorPictureJob.Create(TStringArray.Create('ann@example.com',
    '7+bo@users.noreply.github.com', 'not an address'), Dir);
  try
    Job.Start;
    Job.WaitFor;
    AssertEquals(3, Length(Job.Pictures));
    AssertEquals('the kept picture', Png, Job.Pictures[0]);
    AssertEquals('kept as none', '', Job.Pictures[1]);
    AssertEquals('no address', '', Job.Pictures[2]);
    AssertTrue('a kept picture is an answer', Job.Answered[0]);
    AssertTrue('a kept none is an answer', Job.Answered[1]);
    AssertTrue('no address is an answer', Job.Answered[2]);
  finally
    Job.Free;
    DeleteFile(Dir + LowerCase(SHA256Print(SHA256String(AuthorPictureUrl('ann@example.com')))));
    DeleteFile(Dir + LowerCase(SHA256Print(SHA256String(AuthorPictureUrl(
      '7+bo@users.noreply.github.com')))));
    RemoveDir(Dir);
  end;
end;

initialization
  RegisterTest(TAuthorPicturesTest);
end.
