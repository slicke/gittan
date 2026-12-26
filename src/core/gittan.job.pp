unit gittan.job;

{** The base of Gittan's background jobs: a thread that does one piece of
  work (git, gh or curl) and tells the main thread when it is done.

  The form starts a job, and when it is no longer wanted (another file
  shown, the repository left, the app quit) stops it, which drops the
  handler, so a result still on its way is thrown away. A job that may be
  given up (a blame, a history, a list from GitHub) is also told to end,
  and its Execute may give up early; a commit or a push is never broken
  off, its git runs to the end. The notification goes through Queue, so
  the thread does not wait for the main thread; it is let through only
  while the handler is set and the job has not been told to end. Freeing
  a job drops the handler first, since WaitFor in the main thread lets
  queued calls through while it waits, then waits for the thread, and
  only then do the descendants free what the thread works with.

  An Execute that raises, or ends without Done while the job is still
  wanted, is told to the main thread all the same: DoTerminate, which
  the thread runs after Execute whatever happened, calls Done for it,
  with the exception's message in Error, so the form is never left
  waiting on a job that is gone. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  TGittanJob = class(TThread)
  private
    FOnDone: TNotifyEvent;
    FEndOnStop: boolean;
    FDoneSent: boolean;
    procedure Notify;
  protected
    {** Why the work failed, if it did; empty when it went well. }
    FError: string;
    {** Tells the main thread the work is done, unless the job was told
      to end; the last thing Execute does. }
    procedure Done;
    {** Drops the handlers. A descendant with more of them drops those
      too. }
    procedure Detach; virtual;
    {** Whether the job was told to end, for what asks as it runs. }
    function Cancelled: boolean;
    {** Calls Done when Execute did not, after an exception too. }
    procedure DoTerminate; override;
  public
    {** A job created suspended; Start runs it. AEndOnStop: Stop also
      ends the thread, for work that may be given up. }
    constructor Create(AEndOnStop: boolean);
    destructor Destroy; override;
    {** Drops the handler, so a result still on its way is thrown away,
      ends the thread when the job may be given up, and waits for it
      when AWait is set (as on quitting, so git is not left halfway). A
      job never started is not waited for. }
    procedure Stop(AWait: boolean = False);
    {** Called in the main thread when the work is done. }
    property OnDone: TNotifyEvent read FOnDone write FOnDone;
    {** Why the work failed; empty when it went well. }
    property Error: string read FError;
  end;

  {** The jobs done with whose thread may still run: one given up
    without waiting, or one whose result was taken. Add puts one in;
    FreeFinished frees those whose thread has ended, or every one,
    waiting, with AWait (on the way out), as Destroy does. }
  TGittanJobReaper = class
  private
    FJobs: TList;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(AJob: TThread);
    procedure FreeFinished(AWait: boolean);
    {** The jobs not freed yet. }
    function Count: integer;
  end;

implementation

resourcestring
  rsJobFailed = 'The work stopped on an error.';

constructor TGittanJob.Create(AEndOnStop: boolean);
begin
  inherited Create(True);
  FEndOnStop := AEndOnStop;
end;

destructor TGittanJob.Destroy;
begin
  Detach;
  if FEndOnStop then
    Terminate;
  { Waits for a running thread and removes a Notify still queued. }
  inherited Destroy;
end;

procedure TGittanJob.Notify;
begin
  if Assigned(FOnDone) and not Terminated then
    FOnDone(Self);
end;

procedure TGittanJob.Done;
begin
  FDoneSent := True;
  if not Terminated then
    Queue(@Notify);
end;

function TGittanJob.Cancelled: boolean;
begin
  Result := Terminated;
end;

procedure TGittanJob.DoTerminate;
begin
  if not FDoneSent then
  begin
    if FatalException is Exception then
    begin
      if FError <> '' then
        FError := FError + LineEnding;
      FError := FError + Exception(FatalException).Message;
    end
    else if Assigned(FatalException) then
      FError := FError + rsJobFailed;
    Done;
  end;
  inherited DoTerminate;
end;

procedure TGittanJob.Detach;
begin
  FOnDone := nil;
end;

procedure TGittanJob.Stop(AWait: boolean);
begin
  Detach;
  if FEndOnStop then
    Terminate;
  if AWait and not Suspended then
    WaitFor;
end;

{ ---------------------------------------------------------------------------
  TGittanJobReaper
  --------------------------------------------------------------------------- }

constructor TGittanJobReaper.Create;
begin
  inherited Create;
  FJobs := TList.Create;
end;

destructor TGittanJobReaper.Destroy;
begin
  FreeFinished(True);
  FJobs.Free;
  inherited Destroy;
end;

procedure TGittanJobReaper.Add(AJob: TThread);
begin
  FJobs.Add(AJob);
end;

procedure TGittanJobReaper.FreeFinished(AWait: boolean);
var
  i: integer;
begin
  for i := FJobs.Count - 1 downto 0 do
    if AWait or TThread(FJobs[i]).Finished then
    begin
      TThread(FJobs[i]).Free;
      FJobs.Delete(i);
    end;
end;

function TGittanJobReaper.Count: integer;
begin
  Result := FJobs.Count;
end;

end.
