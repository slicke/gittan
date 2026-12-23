{ Ported from Trndi (https://github.com/slicke/trndi), GPL-3.0. }

unit gittan.ext.grant;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, gittan.ext.perm, gittan.settings;

{** Decide which permissions are granted for an extension before it is loaded.

    Storage (gittan.settings, extensionGrants.<id> in state.json):
      Hash    - SHA-256 of the file contents that was last approved
      Granted - comma-separated promptable groups approved
      Author  - the manifest's author at that approval
      Lead    - where the @paths led then (ExtPathsLead), with fs

    Flow:
      - If the file declares no promptable perms, return baseline silently.
      - If the stored hash matches the current hash, and with fs the @paths
        lead where they did, restore baseline + stored granted set (no
        prompt).
      - Otherwise, ask the host with the requested groups. On accept, save
        the hash and granted set and return baseline + requested. On deny,
        return [] so the caller skips loading the extension. ASettings nil
        asks every time and keeps nothing. ALead is what was approved of
        the @paths, '' without fs. }
function GrantPermissionsFor(const ExtId, FileName, Hash: string;
  const Manifest: TExtManifest; ASettings: TGittanSettings; out ALead: string): TExtPermSet;

implementation

uses
  gittan.ext.host, gittan.ext.fs;

function GrantPermissionsFor(const ExtId, FileName, Hash: string;
  const Manifest: TExtManifest; ASettings: TGittanSettings; out ALead: string): TExtPermSet;
var
  needed, stored: TExtPermSet;
  storedHash, title: string;
  Runs: boolean;
begin
  ALead := '';
  Result := PermBaseline;
  needed := Manifest.Requested * PermPromptable;

  // Nothing promptable requested: baseline only, no prompt.
  if needed = [] then
    Exit;

  // Restore previous decision when the file is unchanged.
  if ASettings <> nil then
  begin
    storedHash := ASettings.ExtPerm(ExtId, 'Hash');
    if epFs in needed then
      ALead := ASettings.ExtPerm(ExtId, 'Lead');
    if (storedHash <> '') and (storedHash = Hash) and
      (not (epFs in needed) or ExtPathsLeadStill(Manifest.Paths, ALead)) then
    begin
      stored := CSVToPermSet(ASettings.ExtPerm(ExtId, 'Granted'));
      { No more than the file asks for, whatever state.json says. }
      Result := PermBaseline + (stored * needed);
      Exit;
    end;
  end;

  // First load or file changed since last grant: ask the user.
  if Manifest.DisplayName <> '' then
    title := Manifest.DisplayName
  else
    title := ExtractFileName(FileName);

  Runs := (epFs in needed) and ExtPathsRunPrograms(Manifest.Paths);
  if ExtHost.AskPermission(title, FileName, Manifest.Author, needed, Manifest.Paths) then
  begin
    // A link put elsewhere while the question was up: what it warns of was not said.
    if (epFs in needed) and not Runs and ExtPathsRunPrograms(Manifest.Paths) then
      Exit([]);
    if epFs in needed then
      ALead := ExtPathsLead(Manifest.Paths);
    Result := PermBaseline + needed;
    if ASettings <> nil then
    begin
      ASettings.SetExtPerm(ExtId, 'Hash', Hash);
      ASettings.SetExtPerm(ExtId, 'Granted', PermSetToCSV(needed));
      ASettings.SetExtPerm(ExtId, 'Author', Manifest.Author);
      ASettings.SetExtPerm(ExtId, 'Lead', ALead);
    end;
  end
  else
    // Denied: skip loading; do not persist (re-ask next launch).
    Result := [];
end;

end.
