unit gittan.ext.loader;

{** Finds the extensions and loads them into the engine: every *.js in
  the extensions folder (TGittanSettings.ExtensionsDir), in the order
  of their names, each with its manifest read (gittan.ext.perm), its
  permissions granted or asked for (gittan.ext.grant), its own context
  made and provisioned (OnProvision registers Gittan's natives in it)
  and its script run. What was found, loaded or not, is in Infos for
  the settings dialog: an extension turned off there is listed and
  skipped, one whose manifest is wrong or whose script failed lists why.
  Reload unloads every context and loads again, so an edited file
  is picked up. Nothing here needs the LCL; the host reports the
  errors. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.ext.engine, gittan.ext.perm, gittan.settings;

type
  {** One extension file as found: its manifest, what it asked for and
    got, and whether it runs. }
  TGittanExtInfo = record
    {** ExtIdFromPath: the file's name without .js, in lower case. }
    Id: string;
    FileName: string;
    DisplayName, Author, Version, Description, Homepage, License: string;
    Requested, Granted: TExtPermSet;
    {** @repos: the repositories it runs for, every one when empty. }
    Repos: TStringArray;
    {** @forges: the forges it runs for, by name in lower case, every
      one when empty. }
    Forges: TStringArray;
    {** @paths: the files and folders Gittan.fs may use. }
    Paths: TStringArray;
    {** What the script uses that @perms does not ask for
      (ExtUnaskedUses), '' for nothing. }
    Unasked: string;
    {** On in the settings. }
    Enabled: boolean;
    {** Has a context in the engine now. }
    Loaded: boolean;
    {** Why it is not loaded, when it is on and is not. }
    Error: string;
    Hash: string;
  end;
  TGittanExtInfos = array of TGittanExtInfo;

  {** Registers the natives of the host program in AExt's context, called
    between the engine's BeginRegistration and EndRegistration. }
  TGittanExtProvision = procedure(AEngine: TGittanExtEngine; AExt: PExtContextInfo) of object;

  { TGittanExtLoader }

  TGittanExtLoader = class
  private
    FSettings: TGittanSettings;
    FInfos: TGittanExtInfos;
    FOnProvision: TGittanExtProvision;
    FLoading, FReloading: boolean;
    FModulesDigest: string;
    { The hashes of the modules FModulesDigest covers, sorted. }
    FModuleHashes: TStringList;
    function ModuleApproved(const ASource: RawByteString): boolean;
    procedure LoadOne(const AFileName: string; ASeen: TStrings);
  public
    constructor Create(ASettings: TGittanSettings);
    destructor Destroy; override;
    {** The folder the extensions are read from, made when missing. }
    function Dir: string;
    {** Loads the extensions of Dir into the engine (made when there is
      none yet). Those loaded before stay: call Unload or Reload first
      for a fresh start. }
    procedure Load;
    {** Unloads every extension and loads the folder again. }
    procedure Reload;
    {** Unloads every extension; Infos is emptied. }
    procedure Unload;
    function Count: integer;
    function Info(AIndex: integer): TGittanExtInfo;
    function FindInfo(const AId: string; out AInfo: TGittanExtInfo): boolean;
    {** What registers the host's natives in each context. }
    property OnProvision: TGittanExtProvision read FOnProvision write FOnProvision;
    {** True while Load runs, so a host that rebuilds its menus on every
      registered command can wait for the end. }
    property Loading: boolean read FLoading;
    {** Whether a Reload is under way, from the unload to the end of the
      load: what is registered meanwhile is not what will be, so a menu
      or a tab is not built from it. CommandsChanged comes once it is
      done. }
    property Reloading: boolean read FReloading;
    property Settings: TGittanSettings read FSettings;
  end;

implementation

uses
  gittan.ext.host, gittan.ext.grant, gittan.ext.modules, gittan.ext.promise, gittan.textfile,
  gittan.forge, gittan.ext.fs;

resourcestring
  rsExtReadFailed = 'The extension file could not be read';
  rsExtBadName = 'The extension file "%s" was not loaded: its name is the key of its settings, so it cannot hold a tab, a line end or another control character. Rename the file.';
  rsExtInvalidManifest = 'The manifest of %s is not valid';
  rsExtDupId = 'The extension file "%s" was not loaded: apart from letter case, its name matches "%s", so both would share the same settings and permissions. Rename one of the files.';
  rsExtDenied = 'The permissions it asks for were not granted';
  rsExtChangedWhileAsked = 'The file or a module beside it changed while Gittan asked; reload the extensions to be asked about what is there now';
  rsExtOff = 'Turned off';
  rsExtNoEngine = 'The extension engine could not be started';
  rsExtUnknownForge = 'Unknown forge in @forges: %s (Gittan knows %s)';
  rsExtUnaskedTitle = '%s uses what it does not ask for';
  rsExtUnaskedText = '%s, which its @perms leaves out, so the code that uses it fails. Add it to @perms in %s, ' +
    'or check for it first with Gittan.permissions.has().';

constructor TGittanExtLoader.Create(ASettings: TGittanSettings);
begin
  inherited Create;
  FSettings := ASettings;
  FModuleHashes := TStringList.Create;
  FModuleHashes.Sorted := True;
end;

destructor TGittanExtLoader.Destroy;
begin
  OnModuleApproval := nil;
  FModuleHashes.Free;
  inherited Destroy;
end;

function TGittanExtLoader.Dir: string;
begin
  Result := FSettings.ExtensionsDir;
  ForceDirectories(Result);
end;

function TGittanExtLoader.Count: integer;
begin
  Result := Length(FInfos);
end;

function TGittanExtLoader.Info(AIndex: integer): TGittanExtInfo;
begin
  Result := FInfos[AIndex];
end;

function TGittanExtLoader.FindInfo(const AId: string; out AInfo: TGittanExtInfo): boolean;
var
  i: integer;
begin
  for i := 0 to High(FInfos) do
    if FInfos[i].Id = AId then
    begin
      AInfo := FInfos[i];
      Exit(True);
    end;
  AInfo := Default(TGittanExtInfo);
  Result := False;
end;

{ Adds the files under ADir (ending in a delimiter), not through a link,
  to AFiles as paths after the extensions folder's AFolderLen characters. }
procedure ListModules(const ADir: string; AFolderLen: integer; AFiles: TStrings);
var
  Sr: TSearchRec;
begin
  if FindFirst(ADir + AllFilesMask, faAnyFile, Sr) <> 0 then
    Exit;
  try
    repeat
      if (Sr.Name = '.') or (Sr.Name = '..') or IsLinkPath(ADir + Sr.Name) then
        Continue;
      if (Sr.Attr and faDirectory) <> 0 then
        ListModules(ADir + Sr.Name + PathDelim, AFolderLen, AFiles)
      else
        AFiles.Add(Copy(ADir + Sr.Name, AFolderLen + 1, MaxInt));
    until FindNext(Sr) <> 0;
  finally
    FindClose(Sr);
  end;
end;

function TGittanExtLoader.ModuleApproved(const ASource: RawByteString): boolean;
begin
  Result := FModuleHashes.IndexOf(HashScript(string(ASource))) >= 0;
end;

{ A digest of every file in the subfolders of AFolder, its path and its
  content; '' when there is none, so a single-file extension's grant keeps
  the hash of its file alone. The hash of each file's content goes to
  AHashes. }
function ModulesDigest(const AFolder: string; AHashes: TStrings = nil): string;
var
  Text: string;
  Sr: TSearchRec;
  Files: TStringList;
  Buf: TStringStream;
  Path: string;
begin
  Result := '';
  Files := TStringList.Create;
  try
    if FindFirst(AFolder + AllFilesMask, faDirectory, Sr) = 0 then
    try
      repeat
        if ((Sr.Attr and faDirectory) <> 0) and (Sr.Name <> '.') and (Sr.Name <> '..') and
          not IsLinkPath(AFolder + Sr.Name) then
          ListModules(AFolder + Sr.Name + PathDelim, Length(AFolder), Files);
      until FindNext(Sr) <> 0;
    finally
      FindClose(Sr);
    end;
    if Files.Count = 0 then
      Exit;
    Files.CaseSensitive := True;
    Files.Sort;
    { One buffer, not a string grown file by file. }
    Buf := TStringStream.Create('');
    try
      for Path in Files do
      try
        Text := string(ReadFileBytes(AFolder + Path));
        Buf.WriteString(Path + #0 + Text + #0);
        if AHashes <> nil then
          AHashes.Add(HashScript(Text));
      except
        Buf.WriteString(Path + #0#1#0);
      end;
      Result := HashScript(Buf.DataString);
    finally
      Buf.Free;
    end;
  finally
    Files.Free;
  end;
end;

{ The hash a grant is kept with: the file's, with the modules' digest when
  there are any. }
function GrantHash(const ASource, ADigest: string): string;
begin
  if ADigest = '' then
    Result := HashScript(ASource)
  else
    Result := HashScript(ASource + #0 + ADigest);
end;


{ A name of @forges that no registered forge has makes the manifest
  invalid, so a typo does not leave the extension out everywhere
  unseen. }
procedure CheckForges(var AManifest: TExtManifest);
var
  Name, Known: string;
  Forge: TGittanForgeClass;
  Found: boolean;
begin
  Known := '';
  for Forge in RegisteredForges do
  begin
    if Known <> '' then
      Known := Known + ', ';
    Known := Known + Forge.Name;
  end;
  if Known = '' then
    Known := 'none';
  for Name in AManifest.Forges do
  begin
    Found := False;
    for Forge in RegisteredForges do
      Found := Found or (LowerCase(Forge.Name) = Name);
    if Found then
      Continue;
    AManifest.IsValid := False;
    if AManifest.ErrorMessage <> '' then
      AManifest.ErrorMessage := AManifest.ErrorMessage + sLineBreak;
    AManifest.ErrorMessage := AManifest.ErrorMessage + Format(rsExtUnknownForge, [Name, Known]);
  end;
end;

procedure TGittanExtLoader.LoadOne(const AFileName: string; ASeen: TStrings);
var
  Inf: TGittanExtInfo;
  Source: RawByteString;
  Manifest: TExtManifest;
  Engine: TGittanExtEngine;
  Ext: PExtContextInfo;
  Res, Lead: string;
  i: integer;
  Asked: boolean;
begin
  Inf := Default(TGittanExtInfo);
  Inf.FileName := AFileName;
  Inf.Id := ExtIdFromPath(AFileName);
  Inf.Enabled := FSettings.ExtEnabled(Inf.Id);
  try
    { The id is the key of the extension's values in settings.json and
      of its grant in state.json. }
    if not ValidExtKey(Inf.Id) then
    begin
      Inf.Error := Format(rsExtBadName, [ExtractFileName(AFileName)]);
      ExtHost.ReportError(ExtractFileName(AFileName), Inf.Error);
      Exit;
    end;
    try
      Source := ReadFileBytes(AFileName);
    except
      Source := '';
      Inf.Error := rsExtReadFailed;
      ExtHost.ReportError(ExtractFileName(AFileName), rsExtReadFailed);
      Exit;
    end;
    Manifest := ParseExtManifest(string(Source));
    Inf.DisplayName := Manifest.DisplayName;
    Inf.Author := Manifest.Author;
    Inf.Version := Manifest.Version;
    Inf.Description := Manifest.Description;
    Inf.Homepage := Manifest.Homepage;
    Inf.License := Manifest.License;
    Inf.Requested := Manifest.Requested;
    Inf.Repos := Manifest.Repos;
    Inf.Forges := Manifest.Forges;
    Inf.Paths := Manifest.Paths;
    CheckForges(Manifest);
    { The modules in the subfolders run under this file's grant, so an
      edit of one asks again as an edit of the file does. }
    Inf.Hash := GrantHash(string(Source), FModulesDigest);
    if not Manifest.IsValid then
    begin
      Inf.Error := Manifest.ErrorMessage;
      ExtHost.ReportError(Format(rsExtInvalidManifest, [ExtractFileName(AFileName)]),
        Manifest.ErrorMessage);
      Exit;
    end;
    if Inf.DisplayName = '' then
      Inf.DisplayName := Inf.Id;
    Inf.Unasked := ExtUnaskedUses(string(Source), Manifest.Requested);
    { Ids are the names in lower case, so Test.js and test.js would share
      their settings and grants: the first wins. ASeen holds id and file
      parted by a tab, which ValidExtKey keeps out of an id, so an id with
      an = is looked up whole. }
    i := ASeen.IndexOfName(Inf.Id);
    if i >= 0 then
    begin
      Inf.Error := Format(rsExtDupId, [ExtractFileName(AFileName), ASeen.ValueFromIndex[i]]);
      ExtHost.ReportError(ExtractFileName(AFileName), Inf.Error);
      Exit;
    end;
    ASeen.Values[Inf.Id] := ExtractFileName(AFileName);
    if not Inf.Enabled then
    begin
      Inf.Error := rsExtOff;
      Exit;
    end;
    Asked := (Manifest.Requested * PermPromptable <> []) and
      ((FSettings.ExtPerm(Inf.Id, 'Hash') <> Inf.Hash) or (epFs in Manifest.Requested));
    Inf.Granted := GrantPermissionsFor(Inf.Id, AFileName, Inf.Hash, Manifest, FSettings, Lead);
    if Inf.Granted = [] then
    begin
      Inf.Error := rsExtDenied;
      Exit;
    end;
    { What was approved is what was read before the question; what runs is
      read after it, so it has to be the same. }
    if Asked then
    try
      if GrantHash(string(ReadFileBytes(AFileName)),
        ModulesDigest(ExtractFilePath(AFileName))) <> Inf.Hash then
      begin
        FSettings.ClearExtPerm(Inf.Id);
        Inf.Granted := [];
        Inf.Error := rsExtChangedWhileAsked;
        ExtHost.ReportError(ExtractFileName(AFileName), Inf.Error);
        Exit;
      end;
    except
      Inf.Granted := [];
      Inf.Error := rsExtReadFailed;
      Exit;
    end;
    { The prompt ran the message loop; the program may be closing. }
    Engine := TGittanExtEngine.Existing;
    if Engine = nil then
      Engine := TGittanExtEngine.Instance;
    if Engine = nil then
    begin
      Inf.Error := rsExtNoEngine;
      Exit;
    end;
    { Said before it runs, as what it runs may fail for it at once. }
    if Inf.Unasked <> '' then
      ExtHost.ReportError(Format(rsExtUnaskedTitle, [Inf.DisplayName]),
        Format(rsExtUnaskedText, [StringReplace(Inf.Unasked, LineEnding, ', ', [rfReplaceAll]),
        ExtractFileName(AFileName)]));
    Ext := Engine.NewExtensionContext(Inf.Id, AFileName, Inf.Hash, Inf.DisplayName,
      Inf.Author, Inf.Granted);
    if Ext = nil then
    begin
      Inf.Error := rsExtNoEngine;
      Exit;
    end;
    { ExtInScope reads it from the context: without it every repository
      is in scope. }
    Ext^.Repos := Inf.Repos;
    Ext^.Forges := Inf.Forges;
    { The scope Gittan.fs is provisioned with. }
    Ext^.Paths := Inf.Paths;
    Ext^.PathsLead := Lead;
    Ext^.Unasked := Inf.Unasked;
    if Assigned(FOnProvision) then
    begin
      Engine.BeginRegistration(Ext);
      try
        FOnProvision(Engine, Ext);
      finally
        Engine.EndRegistration;
      end;
    end;
    { What runs is the text whose hash was granted, not the file read a
      third time, which may be gone or another by now. }
    try
      Res := string(Engine.ExtExecuteSource(Ext, UTF8String(Source)));
    except
      on E: Exception do
      begin
        Inf.Error := E.Message;
        ExtHost.ReportError(ExtractFileName(AFileName), Inf.Error);
        Engine.DropExtensionContext(Ext);
        Exit;
      end;
    end;
    if Engine.LastLoadFailed then
    begin
      { Reported by the engine as it happened. What the script did
        before it threw (a listener, a command, a timer) goes with its
        context, so one shown as not loaded runs nothing. }
      Inf.Error := Copy(Res, 7, MaxInt).Trim;
      Engine.DropExtensionContext(Ext);
    end
    else
      Inf.Loaded := True;
  finally
    SetLength(FInfos, Length(FInfos) + 1);
    FInfos[High(FInfos)] := Inf;
  end;
end;

procedure TGittanExtLoader.Load;
var
  Folder: string;
  Sr: TSearchRec;
  Files, Seen: TStringList;
  FileName: string;
begin
  { Gittan.fs reaches none of the settings folder, whose files say what
    the extensions are granted and what Gittan runs. }
  ExtFsGuarded := [FSettings.Dir];
  Folder := IncludeTrailingPathDelimiter(Dir);
  Files := TStringList.Create;
  Seen := TStringList.Create;
  Seen.NameValueSeparator := #9;
  Seen.CaseSensitive := True;
  FLoading := True;
  try
    if FindFirst(Folder + '*.js', faAnyFile and not faDirectory, Sr) = 0 then
    try
      repeat
        if (Sr.Attr and faDirectory) = 0 then
          Files.Add(Folder + Sr.Name);
      until FindNext(Sr) <> 0;
    finally
      FindClose(Sr);
    end;
    { Case-sensitive, so "first file wins" among case twins is the same
      on every file system. }
    Files.CaseSensitive := True;
    Files.Sort;
    if (Files.Count > 0) and (TGittanExtEngine.Instance = nil) then
      Exit;
    { A grant covers the modules as they are now: one imported later, or
      while a question is up, runs only as it was hashed here. By content
      alone, as a path may be spelled in other ways (case, Unicode). }
    FModuleHashes.Clear;
    FModulesDigest := ModulesDigest(Folder, FModuleHashes);
    OnModuleApproval := @ModuleApproved;
    for FileName in Files do
    begin
      if ExtHost.Terminated then
        Break;
      LoadOne(FileName, Seen);
    end;
  finally
    FLoading := False;
    Seen.Free;
    Files.Free;
    ExtHost.CommandsChanged;
  end;
end;

procedure TGittanExtLoader.Unload;
var
  Engine: TGittanExtEngine;
begin
  Engine := TGittanExtEngine.Existing;
  if Engine <> nil then
    Engine.UnloadExtensions;
  FInfos := nil;
  OnModuleApproval := nil;
  { Their cards go with them. }
  ExtHost.ClearCards('', '');
  ExtHost.CommandsChanged;
end;

{ Refused while a load or an unload is under way: either runs the message
  loop (a permission question, the wait for the promise tasks), and a
  Reload clicked meanwhile would load the extensions beside the ones
  still going, or free those still being loaded. }
procedure TGittanExtLoader.Reload;
var
  Engine: TGittanExtEngine;
begin
  { Existing gives nil once the unload has signalled the promise tasks,
    which is when it waits; Unloading covers the unload hooks before. }
  Engine := TGittanExtEngine.Existing;
  if FLoading or IsExtShuttingDown or ((Engine <> nil) and Engine.Unloading) then
    Exit;
  FReloading := True;
  try
    Unload;
    Load;
  finally
    { Load has queued CommandsChanged, which runs after this. }
    FReloading := False;
  end;
end;

end.
