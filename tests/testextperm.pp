{ Ported from Trndi (https://github.com/slicke/trndi), GPL-3.0. }

unit testextperm;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpcunit, testregistry, gittan.ext.perm;

type
  TExtPermTest = class(TTestCase)
  published
    procedure TestExplicitManifest;
    procedure TestLegacyManifest;
    procedure TestUnknownPermissionIsRejected;
    procedure TestUnknownDirectiveIsRejected;
    procedure TestBaselinePermissionIsAccepted;
    procedure TestAsteriskDecorationIsStripped;
    procedure TestManifestMustStartTheFile;
    procedure TestUtf8BomIsAccepted;
    procedure TestUseStrictPrologueIsSkipped;
    procedure TestBlankLineAfterPrologueIsRejected;
    procedure TestReposDirective;
    procedure TestRemoteUrlKey;
    procedure TestRepoInScope;
    procedure TestForgesDirective;
    procedure TestForgePermission;
    procedure TestPathsDirective;
    procedure TestUnaskedUses;
    procedure TestManyBraces;
    procedure TestBreakPath;
  end;

implementation

procedure TExtPermTest.TestExplicitManifest;
var
  manifest: TExtManifest;
begin
  manifest := ParseExtManifest('/*' + LineEnding +
    '@name Example extension' + LineEnding +
    '@copyright (c) Example author' + LineEnding +
    '@version 1.2.3' + LineEnding +
    '@description Demonstrates manifests' + LineEnding +
    '@homepage https://example.com/extension' + LineEnding +
    '@license MIT' + LineEnding +
    '@perms net, settings' + LineEnding +
    '*/');

  AssertTrue('manifest should be valid', manifest.IsValid);
  AssertEquals('name', 'Example extension', manifest.DisplayName);
  AssertEquals('copyright', '(c) Example author', manifest.Author);
  AssertEquals('version', '1.2.3', manifest.Version);
  AssertEquals('description', 'Demonstrates manifests', manifest.Description);
  AssertEquals('homepage', 'https://example.com/extension', manifest.Homepage);
  AssertEquals('license', 'MIT', manifest.License);
  AssertTrue('net requested', epNet in manifest.Requested);
  AssertTrue('settings requested', epSettings in manifest.Requested);
end;

procedure TExtPermTest.TestLegacyManifest;
var
  manifest: TExtManifest;
begin
  manifest := ParseExtManifest('/* Legacy extension' + LineEnding +
    '(c) Existing author' + LineEnding + '@perms exec */');

  AssertTrue('legacy manifest should remain valid', manifest.IsValid);
  AssertEquals('legacy name', 'Legacy extension', manifest.DisplayName);
  AssertEquals('legacy author', '(c) Existing author', manifest.Author);
  AssertTrue('exec requested', epExec in manifest.Requested);
end;

procedure TExtPermTest.TestUnknownPermissionIsRejected;
var
  manifest: TExtManifest;
begin
  manifest := ParseExtManifest('/*' + LineEnding + '@name Invalid' + LineEnding +
    '@perms net, netwerk' + LineEnding + '*/');

  AssertFalse('unknown permissions must reject the manifest', manifest.IsValid);
  AssertTrue('error identifies the unknown permission',
    Pos('netwerk', manifest.ErrorMessage) > 0);
end;

procedure TExtPermTest.TestUnknownDirectiveIsRejected;
var
  manifest: TExtManifest;
begin
  manifest := ParseExtManifest('/*' + LineEnding + '@name Invalid' + LineEnding +
    '@auther Nobody' + LineEnding + '*/');

  AssertFalse('unknown directives must reject the manifest', manifest.IsValid);
  AssertTrue('error identifies the unknown directive',
    Pos('@auther', manifest.ErrorMessage) > 0);
end;

procedure TExtPermTest.TestBaselinePermissionIsAccepted;
var
  manifest: TExtManifest;
begin
  // Baseline groups are always granted; naming them is pointless but legal.
  manifest := ParseExtManifest('/*' + LineEnding + '@name Baseline' + LineEnding +
    '@perms timers, net' + LineEnding + '*/');

  AssertTrue('baseline permission names must not reject the manifest',
    manifest.IsValid);
  AssertTrue('timers requested', epTimers in manifest.Requested);
  AssertTrue('net requested', epNet in manifest.Requested);
end;

procedure TExtPermTest.TestAsteriskDecorationIsStripped;
var
  manifest: TExtManifest;
begin
  manifest := ParseExtManifest('/*' + LineEnding + ' * @name Decorated' + LineEnding +
    ' * @perms net' + LineEnding + ' */');

  AssertTrue('decorated manifest should be valid', manifest.IsValid);
  AssertEquals('decorated name', 'Decorated', manifest.DisplayName);
  AssertTrue('net requested', epNet in manifest.Requested);
end;

procedure TExtPermTest.TestManifestMustStartTheFile;
var
  manifest: TExtManifest;
begin
  // A block that does not open the file yields no manifest at all - and no
  // error, so the extension loads nameless and without permissions.
  manifest := ParseExtManifest('#!/usr/bin/env node' + LineEnding +
    '/*' + LineEnding + '@name Too late' + LineEnding + '@perms net' + LineEnding + '*/');

  AssertTrue('a missing manifest is not an error', manifest.IsValid);
  AssertEquals('no name is picked up', '', manifest.DisplayName);
  AssertTrue('no permissions are requested', manifest.Requested = []);
end;

procedure TExtPermTest.TestUtf8BomIsAccepted;
var
  manifest: TExtManifest;
begin
  manifest := ParseExtManifest(#$EF#$BB#$BF + '/* @name BOM extension */');

  AssertTrue('manifest after BOM should be valid', manifest.IsValid);
  AssertEquals('name after BOM', 'BOM extension', manifest.DisplayName);
end;

procedure TExtPermTest.TestUseStrictPrologueIsSkipped;
var
  manifest: TExtManifest;
begin
  // TypeScript (6.0+ unconditionally) and Babel prepend a strict-mode
  // prologue when compiling an extension to a plain script; the manifest
  // right after it must still be found.
  manifest := ParseExtManifest('"use strict";' + LineEnding +
    '/*' + LineEnding + '@name Compiled' + LineEnding + '@perms net' + LineEnding + '*/');
  AssertTrue('manifest after "use strict"; should be valid', manifest.IsValid);
  AssertEquals('name after prologue', 'Compiled', manifest.DisplayName);
  AssertTrue('net requested after prologue', epNet in manifest.Requested);

  // Single quotes and CRLF line endings are tolerated too.
  manifest := ParseExtManifest('''use strict'';'#13#10'/* @name Compiled2 */');
  AssertTrue('single-quoted prologue accepted', manifest.IsValid);
  AssertEquals('name after single-quoted prologue', 'Compiled2', manifest.DisplayName);

  // The prologue only excuses itself, nothing else before the manifest.
  manifest := ParseExtManifest('"use strict"; var x = 1;' + LineEnding +
    '/* @name Too late */');
  AssertEquals('code between prologue and manifest still disqualifies it',
    '', manifest.DisplayName);
end;

procedure TExtPermTest.TestBlankLineAfterPrologueIsRejected;
var
  manifest: TExtManifest;
begin
  // The prologue excuses exactly one line ending. Two in a row is a blank
  // line before the manifest, which disqualifies it just as it would in a
  // file without a prologue - for LF, CRLF and CR alike.
  manifest := ParseExtManifest('"use strict";'#10#10'/* @name Too late */');
  AssertEquals('blank LF line after prologue disqualifies the manifest',
    '', manifest.DisplayName);

  manifest := ParseExtManifest('"use strict";'#13#10#13#10'/* @name Too late */');
  AssertEquals('blank CRLF line after prologue disqualifies the manifest',
    '', manifest.DisplayName);

  manifest := ParseExtManifest('"use strict";'#13#13'/* @name Too late */');
  AssertEquals('blank CR line after prologue disqualifies the manifest',
    '', manifest.DisplayName);

  // A single line ending of any flavour remains fine.
  manifest := ParseExtManifest('"use strict";'#13'/* @name CR only */');
  AssertEquals('single CR after prologue accepted', 'CR only', manifest.DisplayName);
  manifest := ParseExtManifest('"use strict";'#10'/* @name LF only */');
  AssertEquals('single LF after prologue accepted', 'LF only', manifest.DisplayName);
end;

procedure TExtPermTest.TestReposDirective;
var
  manifest: TExtManifest;
begin
  manifest := ParseExtManifest('/*' + LineEnding +
    '@name Scoped' + LineEnding +
    '@repos github.com/slicke/*, /work/my repo' + LineEnding +
    '@repos ~/kod/gittan' + LineEnding + '*/');
  AssertTrue('valid', manifest.IsValid);
  AssertEquals('three patterns', 3, Length(manifest.Repos));
  AssertEquals('a remote', 'github.com/slicke/*', manifest.Repos[0]);
  AssertEquals('a root with a space', '/work/my repo', manifest.Repos[1]);
  AssertEquals('a second line adds', '~/kod/gittan', manifest.Repos[2]);

  manifest := ParseExtManifest('/* @name Everywhere */');
  AssertEquals('none without @repos', 0, Length(manifest.Repos));

  manifest := ParseExtManifest('/*' + LineEnding + '@name Empty' + LineEnding +
    '@repos' + LineEnding + '*/');
  AssertFalse('an empty @repos is refused', manifest.IsValid);
  manifest := ParseExtManifest('/* @name X' + LineEnding + '@repos github.com/a/project*/');
  AssertFalse('a wildcard or the end', manifest.IsValid);
  AssertTrue(manifest.ErrorMessage, Pos('put a blank before', manifest.ErrorMessage) > 0);
  manifest := ParseExtManifest('/* @name X' + LineEnding + '@repos github.com/a/project* */');
  AssertTrue(manifest.ErrorMessage, manifest.IsValid);
  AssertEquals('github.com/a/project*', manifest.Repos[0]);

  manifest := ParseExtManifest('/*' + LineEnding + '@name Commas' + LineEnding +
    '@repos , ,' + LineEnding + '*/');
  AssertFalse('commas and blanks are refused', manifest.IsValid);
end;

procedure TExtPermTest.TestRemoteUrlKey;
begin
  AssertEquals('https', 'github.com/slicke/trndi',
    RemoteUrlKey('https://github.com/slicke/trndi.git'));
  AssertEquals('scp form', 'github.com/slicke/trndi',
    RemoteUrlKey('git@github.com:slicke/trndi.git'));
  AssertEquals('ssh with a port', 'example.org/a/b',
    RemoteUrlKey('ssh://git@example.org:2222/a/b.git'));
  AssertEquals('user and password', 'example.org/a/b',
    RemoteUrlKey('https://me:secret@Example.org/A/B/'));
  AssertEquals('a local path stays', '/srv/git/x', RemoteUrlKey('/srv/git/x.git'));
  AssertEquals('IPv6 with a port', '[2001:db8::1]/a/b',
    RemoteUrlKey('ssh://git@[2001:db8::1]:2222/a/b.git'));
  AssertEquals('IPv6 in the scp form', '[2001:db8::1]/a/b',
    RemoteUrlKey('git@[2001:db8::1]:a/b.git'));
  AssertEquals('an IPv6 pattern stays', '[2001:db8::1]/a/b',
    RemoteUrlKey('[2001:db8::1]/a/b'));
end;

procedure TExtPermTest.TestRepoInScope;
const
  Urls = 'remote.origin.url git@github.com:slicke/gittan.git'#10 +
    'remote.fork.url https://gitlab.com/someone/gittan'#10;
begin
  AssertTrue('no patterns is every repository', ExtRepoInScope(nil, '/a', ''));
  AssertTrue('a remote', ExtRepoInScope(['github.com/slicke/gittan'], '/a', Urls));
  AssertTrue('a remote with a wildcard', ExtRepoInScope(['github.com/slicke/*'], '/a', Urls));
  AssertTrue('a pattern written as a URL',
    ExtRepoInScope(['https://gitlab.com/someone/gittan.git'], '/a', Urls));
  AssertTrue('any remote counts', ExtRepoInScope(['gitlab.com/*'], '/a', Urls));
  AssertFalse('another owner', ExtRepoInScope(['github.com/other/*'], '/a', Urls));
  AssertFalse('no remotes', ExtRepoInScope(['github.com/slicke/*'], '/a', ''));
  AssertTrue('a root', ExtRepoInScope(['/work/x'], '/work/x', ''));
  AssertTrue('a root with a trailing slash', ExtRepoInScope(['/work/x/'], '/work/x', ''));
  AssertTrue('a folder of roots', ExtRepoInScope(['/work/*'], '/work/x', ''));
  AssertFalse('another root', ExtRepoInScope(['/work/x'], '/work/y', ''));
  AssertTrue('the home folder',
    ExtRepoInScope(['~/kod/*'], IncludeTrailingPathDelimiter(GetUserDir) + 'kod/x', ''));
  AssertTrue('one of several', ExtRepoInScope(['/nope', 'github.com/slicke/gittan'], '/a', Urls));
end;

procedure TExtPermTest.TestForgesDirective;
var
  manifest: TExtManifest;
begin
  manifest := ParseExtManifest('/*' + LineEnding + '@name Forged' + LineEnding +
    '@forges GitHub, gitlab' + LineEnding + '*/');
  AssertTrue('valid: ' + manifest.ErrorMessage, manifest.IsValid);
  AssertEquals('two', 2, Length(manifest.Forges));
  AssertEquals('lower case', 'github', manifest.Forges[0]);
  AssertEquals('second', 'gitlab', manifest.Forges[1]);
  manifest := ParseExtManifest('/*' + LineEnding + '@name Empty' + LineEnding +
    '@forges ,' + LineEnding + '*/');
  AssertFalse('an empty @forges is refused', manifest.IsValid);
  AssertTrue('every forge without it', ExtForgeInScope(nil, 'GitHub'));
  AssertTrue('also no forge', ExtForgeInScope(nil, ''));
  AssertTrue('its forge, any case', ExtForgeInScope(['github'], 'GitHub'));
  AssertFalse('another forge', ExtForgeInScope(['github'], 'GitLab'));
  AssertFalse('no forge', ExtForgeInScope(['github'], ''));
end;

procedure TExtPermTest.TestForgePermission;
var
  manifest: TExtManifest;
begin
  manifest := ParseExtManifest('/*' + LineEnding + '@name Forge' + LineEnding +
    '@perms forge' + LineEnding + '*/');
  AssertTrue('valid', manifest.IsValid);
  AssertTrue('forge requested', epForge in manifest.Requested);
  AssertFalse('not exec', epExec in manifest.Requested);
  AssertTrue('asked for', epForge in PermPromptable);
  AssertEquals('named', 'forge', PermSetToCSV([epForge]));
end;

{ fs needs @paths and @paths needs fs; a path is absolute or under ~. }
procedure TExtPermTest.TestPathsDirective;
const
  { An absolute path where the tests run: /tmp is not one on Windows. }
  {$IFDEF WINDOWS}
  AbsPattern = 'C:\tmp\x*';
  {$ELSE}
  AbsPattern = '/tmp/x*';
  {$ENDIF}
var
  manifest: TExtManifest;
  Many: string;
  i: integer;
  Start: QWord;
begin
  manifest := ParseExtManifest('/*' + LineEnding + '@name Notes' + LineEnding +
    '@perms fs' + LineEnding + '@paths ~/notes, ' + AbsPattern + LineEnding +
    '@paths ~' + LineEnding + '*/');
  AssertTrue('valid: ' + manifest.ErrorMessage, manifest.IsValid);
  AssertTrue('fs requested', epFs in manifest.Requested);
  AssertTrue('asked for', epFs in PermPromptable);
  AssertEquals('named', 'fs', PermSetToCSV([epFs]));
  AssertEquals('paths', '~/notes|' + AbsPattern + '|~', string.Join('|', manifest.Paths));

  manifest := ParseExtManifest('/*' + LineEnding + '@name Notes' + LineEnding +
    '@perms fs' + LineEnding + '@paths ~/notes, ~/.config/app (read)' + LineEnding + '*/');
  AssertTrue('read only: ' + manifest.ErrorMessage, manifest.IsValid);
  AssertEquals('kept as written', '~/notes|~/.config/app (read)',
    string.Join('|', manifest.Paths));
  manifest := ParseExtManifest('/*' + LineEnding + '@name Notes' + LineEnding +
    '@perms fs' + LineEnding + '@paths (read)' + LineEnding + '*/');
  AssertFalse('a mark alone', manifest.IsValid);
  { A pattern with the comment's end in it ends the manifest: ~/a/ is
    not what was written. The end on the directive's line is the end
    after a blank. }
  manifest := ParseExtManifest('/* @name Notes' + LineEnding + '@perms fs' + LineEnding +
    '@paths ~/a/*/b, ~/c' + LineEnding + '*/');
  AssertFalse('the comment''s end in a pattern', manifest.IsValid);
  manifest := ParseExtManifest('/* @name Notes' + LineEnding + '@perms fs' + LineEnding +
    '@paths ~/notes */');
  AssertTrue('the end on its line: ' + manifest.ErrorMessage, manifest.IsValid);
  AssertEquals('~/notes', string.Join('|', manifest.Paths));

  manifest := ParseExtManifest('/*' + LineEnding + '@name Notes' + LineEnding +
    '@perms fs' + LineEnding + '*/');
  AssertFalse('fs without @paths', manifest.IsValid);
  manifest := ParseExtManifest('/*' + LineEnding + '@name Notes' + LineEnding +
    '@paths ~/notes' + LineEnding + '*/');
  AssertFalse('@paths without fs', manifest.IsValid);
  manifest := ParseExtManifest('/*' + LineEnding + '@name Notes' + LineEnding +
    '@perms fs' + LineEnding + '@paths notes/today' + LineEnding + '*/');
  AssertFalse('relative', manifest.IsValid);
  AssertTrue('says why', Pos('notes/today', manifest.ErrorMessage) > 0);
  manifest := ParseExtManifest('/*' + LineEnding + '@name Notes' + LineEnding +
    '@perms fs' + LineEnding + '@paths , ' + LineEnding + '*/');
  AssertFalse('empty', manifest.IsValid);
  Many := '~/p0';
  for i := 1 to ExtMaxPaths - 1 do
    Many := Many + ', ~/p' + IntToStr(i);
  manifest := ParseExtManifest('/*' + LineEnding + '@name Notes' + LineEnding +
    '@perms fs' + LineEnding + '@paths ' + Many + LineEnding + '*/');
  AssertTrue('as many as a prompt shows: ' + manifest.ErrorMessage, manifest.IsValid);
  manifest := ParseExtManifest('/*' + LineEnding + '@name Notes' + LineEnding +
    '@perms fs' + LineEnding + '@paths ' + Many + LineEnding + '@paths ~/one-more' + LineEnding +
    '*/');
  AssertFalse('one more', manifest.IsValid);
  AssertTrue('says why: ' + manifest.ErrorMessage, Pos('more than', manifest.ErrorMessage) > 0);
  { Very many are counted, said once, and not kept. }
  Many := '~';
  for i := 1 to 100000 do
    Many := Many + ',~';
  Start := GetTickCount64;
  manifest := ParseExtManifest('/*' + LineEnding + '@name Notes' + LineEnding +
    '@perms fs' + LineEnding + '@paths ' + Many + LineEnding + '@repos ' + Many + LineEnding +
    '*/');
  AssertTrue('took ' + IntToStr(GetTickCount64 - Start) + ' ms', GetTickCount64 - Start < 5000);
  AssertFalse(manifest.IsValid);
  AssertEquals('said once', 'names 100001 paths', Copy(manifest.ErrorMessage,
    Pos('names', manifest.ErrorMessage), Length('names 100001 paths')));
  AssertEquals(1, Length(manifest.ErrorMessage.Split([sLineBreak])));
  AssertEquals('kept to the limit', ExtMaxPaths, Length(manifest.Paths));
  AssertEquals('every repository pattern', 100001, Length(manifest.Repos));
end;

procedure TExtPermTest.TestUnaskedUses;
begin
  AssertEquals('fs left out', 'Gittan.fs needs fs',
    ExtUnaskedUses('Gittan.fs.readText("~/a");', [epUI]));
  AssertEquals('asked for', '', ExtUnaskedUses('Gittan.fs.readText("~/a");', [epFs]));
  AssertEquals('two, in the order of the table', 'Gittan.repo needs data' + LineEnding +
    'Gittan.net needs net', ExtUnaskedUses('Gittan.net.fetch(u); Gittan.repo.root();', []));
  AssertEquals('forges is not forge', 'Gittan.forges needs forge',
    ExtUnaskedUses('Gittan.forges.gh.run([]);', []));
  AssertEquals('one exec for git and exec', 'Gittan.git needs exec',
    ExtUnaskedUses('Gittan.git.run([]);', [epData]));
  AssertEquals('typeof guards it', '',
    ExtUnaskedUses('if (typeof Gittan.net !== "undefined") Gittan.net.fetch(u);', []));
  AssertEquals('has guards it', '',
    ExtUnaskedUses('if (Gittan.permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('?. guards it', '', ExtUnaskedUses('Gittan.net?.fetch(u);', []));
  AssertEquals('another name', '', ExtUnaskedUses('MyGittan.fsx = 1; Gittan.fsx();', []));
  AssertEquals('imported', 'Gittan.fs needs fs' + LineEnding + 'Gittan.net needs net',
    ExtUnaskedUses('import { ui, fs, net as n } from "gittan";' + LineEnding + 'fs.list("~");', []));
  AssertEquals('by a name in quotes', 'Gittan.fs needs fs' + LineEnding + 'Gittan.net needs net',
    ExtUnaskedUses('import { "fs" as files, ''net'' as n } from "gittan";', []));
  AssertEquals('imported from elsewhere', '',
    ExtUnaskedUses('import { fs } from "./lib.js";', []));
  AssertEquals('a tab before as', 'Gittan.fs needs fs',
    ExtUnaskedUses('import {fs'#9'as f} from "gittan";', []));
  AssertEquals('U+00A0 before as', 'Gittan.fs needs fs',
    ExtUnaskedUses('import {fs'#$C2#$A0'as f} from "gittan";', []));
  AssertEquals('a byte order mark before import', 'Gittan.fs needs fs',
    ExtUnaskedUses(#$EF#$BB#$BF'import {fs} from "gittan";', []));
  AssertEquals('U+00A0 before import', 'Gittan.fs needs fs',
    ExtUnaskedUses('x;'#$C2#$A0'import {fs} from "gittan";', []));
  AssertEquals('a letter beyond ASCII is of the name', '',
    ExtUnaskedUses('import {fs'#$C3#$A9'} from "gittan";', []));
  AssertEquals('a line break before as', 'Gittan.fs needs fs',
    ExtUnaskedUses('import {' + LineEnding + '  fs' + LineEnding + '  as f' + LineEnding +
    '} from "gittan";', []));
  AssertEquals('typeof another name guards nothing', 'Gittan.fs needs fs',
    ExtUnaskedUses('typeof Gittan.fsx; Gittan.fs.readText("~/a");', []));
  AssertEquals('has with spaces guards it', '',
    ExtUnaskedUses('if (Gittan.permissions.has( "net" )) Gittan.net.fetch(u);', []));
  AssertEquals('imported permissions guards it', '',
    ExtUnaskedUses('import { permissions } from "gittan"; if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('imported as something else, permissions its own', 'Gittan.net needs net',
    ExtUnaskedUses('import { permissions as p } from "gittan"; const permissions = new Set(["net"]);' +
    ' if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('another import called permissions', 'Gittan.net needs net',
    ExtUnaskedUses('import { ui as permissions } from "gittan";' +
    ' if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('imported beside an alias', '',
    ExtUnaskedUses('import { ui as u, permissions } from "gittan";' +
    ' if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('has in single quotes guards it', '',
    ExtUnaskedUses('if (Gittan.permissions.has(''net'')) Gittan.net.fetch(u);', []));
  AssertEquals('has of another group guards nothing', 'Gittan.net needs net',
    ExtUnaskedUses('if (Gittan.permissions.has("network")) Gittan.net.fetch(u);', []));
  AssertEquals('a no-break space after typeof guards it', '',
    ExtUnaskedUses('typeof' + #$C2#$A0 + 'Gittan.fs; Gittan.fs.readText("~/a");', []));
  AssertEquals('one around the dot', '',
    ExtUnaskedUses('typeof Gittan' + #$E2#$80#$83 + '.' + #$C2#$A0 + 'fs;', []));
  AssertEquals('a comment in the binding', '',
    ExtUnaskedUses('const { /* context */ permissions } = Gittan;' +
    ' if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('a line comment in it', '',
    ExtUnaskedUses('const {' + LineEnding + '  // which' + LineEnding + '  permissions } = Gittan;' +
    ' if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('a tab after typeof guards it', '',
    ExtUnaskedUses('if (typeof'#9'Gittan.net !== "undefined") Gittan.net.fetch(u);', []));
  AssertEquals('typeof in brackets guards it', '',
    ExtUnaskedUses('if (typeof(Gittan.net) !== "undefined") Gittan.net.fetch(u);', []));
  AssertEquals('typeofGittan is a name of its own', 'Gittan.net needs net',
    ExtUnaskedUses('typeofGittan.net; Gittan.net.fetch(u);', []));
  AssertEquals('?. on another object guards nothing', 'Gittan.fs needs fs',
    ExtUnaskedUses('const MyGittan = {}; MyGittan.fs?.readText("~/a"); Gittan.fs.readText("~/a");', []));
  AssertEquals('?. of a member named Gittan guards nothing', 'Gittan.fs needs fs',
    ExtUnaskedUses('o.Gittan.fs?.readText("~/a"); Gittan.fs.readText("~/a");', []));
  AssertEquals('a member of something else is not it', '',
    ExtUnaskedUses('panel.Gittan.fs.refresh();', []));
  AssertEquals('nor with whitespace around the dot', '',
    ExtUnaskedUses('panel . Gittan.fs.refresh(); panel'#10'  .Gittan . fs.refresh();', []));
  AssertEquals('nor with comments around it', '',
    ExtUnaskedUses('panel . /* c */ Gittan.fs.refresh(); panel. // c'#10'  Gittan . fs.x();', []));
  AssertEquals('a comment that ends in a dot is no object', 'Gittan.fs needs fs',
    ExtUnaskedUses('// Reads the file.'#10'Gittan.fs.readText("~/a");', []));
  AssertEquals('nor a string with a comment''s start and a dot', 'Gittan.fs needs fs',
    ExtUnaskedUses('f("a//b.");'#10'/* See a. */ Gittan.fs.readText("~/a");', []));
  AssertEquals('comments in a guard', '',
    ExtUnaskedUses('if (Gittan.permissions /* c */ . // c'#10'has( /* c */ "net" )) Gittan.net.fetch(u);', []));
  AssertEquals('a comment in a use', 'Gittan.fs needs fs',
    ExtUnaskedUses('Gittan /* c */ .fs.readText("~/a");', []));
  AssertEquals('a comment alone between two words', '',
    ExtUnaskedUses('typeof/* c */Gittan.net; Gittan.net.fetch(u);', []));
  AssertEquals('a spread and a comment', 'Gittan.fs needs fs',
    ExtUnaskedUses('f(... /* c */ Gittan.fs.x);', []));
  AssertEquals('a spread and a blank', 'Gittan.fs needs fs',
    ExtUnaskedUses('f(... Gittan.fs.x);', []));
  AssertEquals('typeof of it in brackets, then a member', 'Gittan.fs needs fs',
    ExtUnaskedUses('typeof(Gittan.fs).readText;', []));
  AssertEquals('a name that ends in it, beyond ASCII', '',
    ExtUnaskedUses('const αGittan = {fs: {x: 1}}; αGittan.fs.x; Gittan.fså;', []));
  AssertEquals('after a byte order mark', 'Gittan.fs needs fs',
    ExtUnaskedUses(#$EF#$BB#$BF'Gittan.fs.x;', []));
  AssertEquals('after a blank beyond ASCII', 'Gittan.fs needs fs',
    ExtUnaskedUses('f('#$C2#$A0'Gittan.fs'#$C2#$A0');', []));
  AssertEquals('permissions of its own guards nothing', 'Gittan.net needs net',
    ExtUnaskedUses('const permissions = new Set(["net"]); if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('permissions taken from Gittan guards it', '',
    ExtUnaskedUses('const { permissions } = Gittan; if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('without blanks', '',
    ExtUnaskedUses('const {permissions}=Gittan; if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('among others', '',
    ExtUnaskedUses('const {ui: {toast}, permissions = {}, api} = Gittan;' +
    ' if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('another name taken', 'Gittan.net needs net',
    ExtUnaskedUses('const { ui } = Gittan; const permissions = new Set(["net"]);' +
    ' if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('called something else', 'Gittan.net needs net',
    ExtUnaskedUses('const {permissions: p, ui: {permissions}} = Gittan;' +
    ' if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('or by its name', '',
    ExtUnaskedUses('const permissions = Gittan.permissions; if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('nor are the dots of a spread', 'Gittan.fs needs fs',
    ExtUnaskedUses('f(...Gittan.fs.x);', []));
  AssertEquals('typeof a member of it guards nothing', 'Gittan.fs needs fs',
    ExtUnaskedUses('if (typeof Gittan.fs.readText === "function") Gittan.fs.readText("~/a");', []));
  AssertEquals('much whitespace before the module', 'Gittan.fs needs fs',
    ExtUnaskedUses('import { fs } from' + LineEnding + StringOfChar(' ', 24) + '"gittan";', []));
  AssertEquals('much whitespace before from', 'Gittan.fs needs fs',
    ExtUnaskedUses('import { fs }' + StringOfChar(' ', 48) + 'from ''gittan'';', []));
  AssertEquals('from a module named after it', '',
    ExtUnaskedUses('import { fs } from "gittan-lib";', []));
  AssertEquals('whitespace around the dot', 'Gittan.fs needs fs',
    ExtUnaskedUses('Gittan . fs.readText("~/a");', []));
  AssertEquals('after a comment', 'Gittan.fs needs fs',
    ExtUnaskedUses('import { /* the journal */ fs } from "gittan";', []));
  AssertEquals('after a line comment', 'Gittan.fs needs fs',
    ExtUnaskedUses('// an import' + LineEnding + 'import /* { */ {' + LineEnding +
    '  // for the journal' + LineEnding + '  fs as f, } from "gittan";', []));
  AssertEquals('after another import', 'Gittan.fs needs fs',
    ExtUnaskedUses('import "./a.js"' + LineEnding + 'import b, {c} from "./b.js"' + LineEnding +
    'import {fs}from"gittan"', []));
  AssertEquals('only begins like it', '',
    ExtUnaskedUses('importantValue = { fs } from "gittan";', []));
end;

{ Each brace before a "= Gittan" is looked at once: a script a tool made
  may have very many. }
procedure TExtPermTest.TestManyBraces;
const
  { Constants, as FPC 3.2.2 cuts the strings of a for-in literal. }
  Openers: array[0..1] of string = ('/*', '//');
  Guards: array[0..1] of string = ('typeof Gittan.fs /*', '/* typeof Gittan.fs /**/');
  LineEnds: array[0..3] of string = (#10, #13, #$E2#$80#$A8, #$E2#$80#$A9);
var
  Script, Big: string;
  i: integer;
  Start: QWord;
begin
  Script := 'const s = "';
  for i := 1 to 30000 do
    Script := Script + '}=Gittan;';
  for i := 1 to 30000 do
    Script := Script + '{permissions:';
  for i := 1 to 30000 do
    Script := Script + '}=Gittan;';
  Start := GetTickCount64;
  AssertEquals('', ExtUnaskedUses(Script + '";', []));
  AssertTrue('took ' + IntToStr(GetTickCount64 - Start) + ' ms', GetTickCount64 - Start < 5000);
  AssertEquals('and found after them', '', ExtUnaskedUses(Script + '"; const { permissions } = Gittan;' +
    ' if (permissions.has("net")) Gittan.net.fetch(u);', []));
  { Each property of nested braces starts in the same comment. }
  for Script in Openers do
  begin
    Big := 'const s="';
    for i := 1 to 100000 do
      Big := Big + '{' + Script;
    if Script = '/*' then
      Big := Big + '*/'
    else
      Big := Big + #10;
    for i := 1 to 100000 do
      Big := Big + '}';
    Start := GetTickCount64;
    AssertEquals('', ExtUnaskedUses(Big + '";', []));
    AssertTrue(Script + ' took ' + IntToStr(GetTickCount64 - Start) + ' ms',
      GetTickCount64 - Start < 5000);
  end;
  { One import with many names, and many imports. }
  Big := 'import {';
  for i := 1 to 100000 do
    Big := Big + 'fs,';
  Big := Big + 'net} from "gittan";';
  for i := 1 to 100000 do
    Big := Big + 'import {ui} from "gittan";';
  Start := GetTickCount64;
  AssertEquals('Gittan.fs needs fs' + LineEnding + 'Gittan.net needs net', ExtUnaskedUses(Big, [epUI]));
  AssertTrue('imports took ' + IntToStr(GetTickCount64 - Start) + ' ms',
    GetTickCount64 - Start < 5000);
  AssertEquals('"/*/" closes no comment', 'Gittan.net needs net', ExtUnaskedUses(
    'const { /*/ permissions } = Gittan; */ x } = y; if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('a brace in a comment in the binding', '', ExtUnaskedUses(
    'const { /* } */ permissions } = Gittan; if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('a name in quotes', '', ExtUnaskedUses(
    'const {"permissions": permissions} = Gittan; if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('in single ones', '', ExtUnaskedUses(
    'const {''permissions'' : permissions} = Gittan; if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('by another name', 'Gittan.net needs net', ExtUnaskedUses(
    'const {"permissions": p} = Gittan; if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('an address in a string is no comment', '', ExtUnaskedUses(
    'const url = "https://example.com"; const {permissions} = Gittan;' + LineEnding +
    'if (permissions.has("net")) Gittan.net.fetch(url);', []));
  AssertEquals('nor after an escaped quote', '', ExtUnaskedUses(
    'const s = ''it\''s //''; const {permissions} = Gittan;' +
    ' if (permissions.has("net")) Gittan.net.fetch(s);', []));
  AssertEquals('nor in a template of more lines', '', ExtUnaskedUses(
    'const s = `a' + LineEnding + '/*`; const {permissions} = Gittan;' +
    ' if (permissions.has("net")) Gittan.net.fetch(s);', []));
  AssertEquals('nor an escaped slash in a regular expression', '', ExtUnaskedUses(
    'const r = /\/*x/; const {permissions} = Gittan;' +
    ' if (permissions.has("net")) Gittan.net.fetch(r);', []));
  AssertEquals('a backtick in a regular expression opens no template', '', ExtUnaskedUses(
    'const tick = /`/;'#10'const { /* } */ permissions } = Gittan;'#10 +
    'if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('nor one in brackets with a slash, after a word', 'Gittan.fs needs fs', ExtUnaskedUses(
    'const f = (s) => { return /[/`]/g.test(s) };'#10'// Reads it.'#10'Gittan.fs.readText("~/a");', []));
  AssertEquals('one that divides begins none', '', ExtUnaskedUses(
    'const a = b / c, s = `/`, {/* } */ permissions} = Gittan;'#10 +
    'if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('nor after a bracket', '', ExtUnaskedUses(
    'const a = (b) / c, d = `${a / 2}/`; const {/* } */ permissions} = Gittan;'#10 +
    'if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('after a condition', '', ExtUnaskedUses(
    'if (f(1) && (true)) /`/.test("x");'#10'const { /* } */ permissions } = Gittan;'#10 +
    'if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('after a block', '', ExtUnaskedUses(
    'if (true) {} /`/.test("x");'#10'const { /* } */ permissions } = Gittan;'#10 +
    'if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('an object is divided', '', ExtUnaskedUses(
    'x = {a: {}} / 2; y = "`/"; const { /* } */ permissions } = Gittan;'#10 +
    'if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('and what a loop goes through', '', ExtUnaskedUses(
    'for await (const a of b) /`/.test(a);'#10'const { /* } */ permissions } = Gittan;'#10 +
    'if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('other brackets are divided', 'Gittan.net needs net', ExtUnaskedUses(
    'x = (a + b) / 2; Gittan.net.fetch(u); y = o.if(a) / 2; ', []));
  AssertEquals('after a word and a blank beyond ASCII', '', ExtUnaskedUses(
    'function f() { return'#$C2#$A0'/`/; }'#10'const { /* } */ permissions } = Gittan;'#10 +
    'if (permissions.has("net")) Gittan.net.fetch(u);', []));
  AssertEquals('nor after a member of a word''s name', '', ExtUnaskedUses(
    'const a = b. return / c, s = `/`, {/* } */ permissions} = Gittan;'#10 +
    'if (permissions.has("net")) Gittan.net.fetch(u);', []));
  { Very many that begin on one line, and none that ends. }
  Big := '';
  for i := 1 to 100000 do
    Big := Big + 'return / [ ';
  Start := GetTickCount64;
  AssertEquals('', ExtUnaskedUses(Big, []));
  AssertTrue('regular expressions took ' + IntToStr(GetTickCount64 - Start) + ' ms',
    GetTickCount64 - Start < 5000);
  AssertEquals('a quote in a comment opens no string', '', ExtUnaskedUses(
    '/* it''s ` */ const { /* } */ permissions } = Gittan;' +
    ' if (permissions.has("net")) Gittan.net.fetch(u);', []));
  { Many guards before one comment, and before a row of them. }
  for Script in Guards do
  begin
    Big := '';
    for i := 1 to 50000 do
      Big := Big + Script;
    { The first kind has no end of its own. }
    if Pos('*/', Script) = 0 then
      Big := Big + '*/';
    Start := GetTickCount64;
    AssertEquals('Gittan.fs needs fs', ExtUnaskedUses(Big + ' .readText;', []));
    AssertTrue(Script + ' took ' + IntToStr(GetTickCount64 - Start) + ' ms',
      GetTickCount64 - Start < 5000);
  end;
  { U+2028 and U+2029 end a line comment too. }
  for Script in LineEnds do
  begin
    AssertEquals('the member after the line', 'Gittan.fs needs fs',
      ExtUnaskedUses('typeof Gittan.fs // x' + Script + '.readText;', []));
    AssertEquals('an import after the line', 'Gittan.fs needs fs',
      ExtUnaskedUses('import // x' + Script + '{fs} from "gittan"; fs.readText("a");', []));
  end;
  AssertEquals('a comment before the member', 'Gittan.fs needs fs',
    ExtUnaskedUses('typeof Gittan.fs /* c */ .readText;', []));
  AssertEquals('in brackets too', 'Gittan.fs needs fs',
    ExtUnaskedUses('typeof (Gittan.fs) // c' + LineEnding + '.readText;', []));
  AssertEquals('a comment after the guard alone', '',
    ExtUnaskedUses('typeof Gittan.fs /* c */; Gittan.fs.readText("~/a");', []));
end;

{ A long path is broken after a separator, else where a character starts. }
procedure TExtPermTest.TestBreakPath;
begin
  AssertEquals('short', '  ~/a', BreakPath('~/a', '  ', 10));
  AssertEquals('after a separator', '~/notes/' + LineEnding + 'commits', BreakPath('~/notes/commits', '', 10));
  AssertEquals('none to break at', 'abcdefghij' + LineEnding + 'kl', BreakPath('abcdefghijkl', '', 10));
  AssertEquals('not in a character', 'abcdefghi' + LineEnding + #$C3#$A9'x', BreakPath('abcdefghi'#$C3#$A9'x', '', 10));
end;

initialization
  RegisterTest(TExtPermTest);

end.
