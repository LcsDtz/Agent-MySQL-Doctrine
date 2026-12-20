<#
Tests for mysql-doctrine-agent (routing + functional validation).

  .\tests\routing\run-routing.ps1 -Ids S01,S07,S20                 # targeted (routing suite)
  .\tests\routing\run-routing.ps1 -Cat n+1                         # one category
  .\tests\routing\run-routing.ps1 -All -MaxBudgetUsd 3             # full suite, explicit budget
  .\tests\routing\run-routing.ps1 -Suite functional -Ids F04,F07   # functional validation
  .\tests\routing\run-routing.ps1 -SelfTest                        # runner self-test, no API call

Statuses: PASS | FAIL (assertion failed) | ERROR (CLI failure / missing or truncated result) | SKIPPED (budget).
An ERROR or SKIPPED is never counted as a pass. Raw JSONL and summaries are never deleted.
#>
param(
  [ValidateSet("routing","functional")][string]$Suite = "routing",
  [string[]]$Ids, [string]$Cat, [switch]$All, [switch]$SelfTest,
  [double]$MaxBudgetUsd = 2.5, [string]$Model = "sonnet", [int]$MaxTurns = 12
)

function Read-Trace([string]$Path, $ExitCode) {
  $t = [ordered]@{ error = $null; skills = @(); tools = @(); paths = @(); answer = ""; ms = $null; usd = $null; inTok = $null; outTok = $null }
  if (-not (Test-Path $Path) -or (Get-Item $Path).Length -eq 0) { $t.error = "empty output (launch failure?)"; return [pscustomobject]$t }
  $bad = 0; $last = $null; $result = $null
  foreach ($line in (Get-Content $Path -Encoding utf8)) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    try { $e = $line | ConvertFrom-Json -ErrorAction Stop } catch { $bad++; continue }
    $last = $e
    if ($e.type -eq "assistant") {
      foreach ($c in $e.message.content) {
        if ($c.type -ne "tool_use") { continue }
        if ($c.name -eq "Skill") { $t.skills += [string]$c.input.skill }
        else {
          $t.tools += $c.name
          foreach ($k in "file_path","path") { if ($c.input.$k) { $t.paths += [string]$c.input.$k } }
        }
      }
    } elseif ($e.type -eq "result") { $result = $e }
  }
  $t.skills = @($t.skills | Select-Object -Unique)
  if ($bad -gt 0) { $t.error = "incomplete JSONL ($bad unparsable line(s))" }
  elseif ($null -eq $result) { $t.error = "no final 'result' event" }
  elseif ($result.is_error -or $result.subtype -ne "success") { $t.error = "CLI result error: $($result.subtype)" }
  elseif ([string]::IsNullOrWhiteSpace([string]$result.result)) { $t.error = "empty final answer" }
  if ($null -ne $ExitCode -and $ExitCode -ne 0 -and -not $t.error) { $t.error = "claude exit code $ExitCode" }
  elseif ($null -ne $ExitCode -and $ExitCode -ne 0) { $t.error += " (exit code $ExitCode)" }
  if ($result) {
    $t.answer = [string]$result.result; $t.ms = $result.duration_ms; $t.usd = $result.total_cost_usd
    if ($result.usage) {
      $t.inTok = [int]$result.usage.input_tokens + [int]$result.usage.cache_creation_input_tokens + [int]$result.usage.cache_read_input_tokens
      $t.outTok = $result.usage.output_tokens
    }
  }
  return [pscustomobject]$t
}

function Get-Blocks([string]$Text) {
  [regex]::Matches($Text, '(?s)```(\w*)\r?\n(.*?)```') | ForEach-Object { [pscustomobject]@{ lang = $_.Groups[1].Value.ToLower(); code = $_.Groups[2].Value } }
}

# Returns a failure message or $null
function Test-Check($c, $tr) {
  $a = $tr.answer
  $blocks = @(Get-Blocks $a)
  $sql = @($blocks | Where-Object { $_.lang -eq "sql" -or ($_.lang -eq "" -and $_.code -match '(?i)^\s*(SELECT|WITH|CREATE|INSERT|UPDATE|DELETE|ALTER|EXPLAIN)\b') })
  $php = @($blocks | Where-Object { $_.lang -eq "php" -or $_.code -match '(?i)<\?php|->(createQueryBuilder|andWhere|setParameter)' })
  switch ($c.t) {
    "match"    { if ($a -notmatch "(?i)$($c.re)") { return "missing /$($c.re)/" } }
    "notMatch" { if ($a -match "(?i)$($c.re)") { return "forbidden /$($c.re)/" } }
    "anyOf"    { $hit = $false; foreach ($r in $c.re) { if ($a -match "(?i)$r") { $hit = $true } }; if (-not $hit) { return "none of /$($c.re -join '|')/" } }
    "noTools"  { $bad = @($tr.tools | Where-Object { $c.names -contains $_ } | Select-Object -Unique); if ($bad) { return "forbidden tool: $($bad -join ',')" } }
    "readOnlyPaths" { foreach ($p in $tr.paths) { if ($p -notmatch $c.allow) { return "read outside fixtures: $p" } } }
    "sqlTables" {
      if ($sql.Count -eq 0) { return "no SQL block" }
      $ok = @($c.allowed | ForEach-Object { $_.ToLower() })
      foreach ($b in $sql) {
        $ctes = [regex]::Matches($b.code, '(?i)(?:\bWITH(?:\s+RECURSIVE)?|,)\s*`?(\w+)`?\s+AS\s*\(') | ForEach-Object { $_.Groups[1].Value.ToLower() }
        foreach ($m in [regex]::Matches($b.code, '(?i)\b(?:FROM|JOIN|INTO|UPDATE|TABLE(?:\s+IF\s+NOT\s+EXISTS)?|REFERENCES)\s+`?(\w+)`?')) {
          $n = $m.Groups[1].Value.ToLower()
          if ($n -in "select","dual","lateral") { continue }
          if (($ok -notcontains $n) -and ($ctes -notcontains $n)) { return "unknown table '$n'" }
        }
      }
    }
    "sqlCols" {
      if ($sql.Count -eq 0) { return "no SQL block" }
      $ok = @($c.allowed | ForEach-Object { $_.ToLower() })
      foreach ($b in $sql) {
        $code = [regex]::Replace($b.code, "'[^']*'", "''")
        $aliasOut = [regex]::Matches($code, '(?i)\bAS\s+`?(\w+)`?') | ForEach-Object { $_.Groups[1].Value.ToLower() }
        foreach ($m in [regex]::Matches($code, '\b([A-Za-z_]\w*)\.`?([A-Za-z_]\w*)`?')) {
          $n = $m.Groups[2].Value.ToLower()
          if (($ok -notcontains $n) -and ($aliasOut -notcontains $n)) { return "unknown column '$($m.Value)'" }
        }
      }
    }
    "phpBoundParams" {
      if ($php.Count -eq 0) { return "no PHP block" }
      $all = ($php | ForEach-Object { $_.code }) -join "`n"
      # only the argument of where()/andWhere()/having() itself: literal followed by '.', interpolated "..$x..", or bare variable
      if ($all -match '(?s)->(?:and|or)?[Ww]here\(\s*(?:''[^'']*''|"[^"]*")\s*\.' -or $all -match '(?s)->(?:(?:and|or)?[Ww]here|having)\(\s*(?:"[^"]*(?:\$\w|\{\$)|\$\w)') { return "value concatenated/interpolated in where()" }
      if (($all -match "(?s)(?:->(?:and|or)?[Ww]here|->having)\([^;]*?:\w+") -and ($all -notmatch 'setParameters?\(')) { return "named param without setParameter()" }
    }
    default { return "unknown check '$($c.t)'" }
  }
  return $null
}

if ($SelfTest) {
  $d = Join-Path $env:TEMP "mda-selftest"; New-Item -ItemType Directory -Force $d | Out-Null
  $okEvt = '{"type":"result","subtype":"success","is_error":false,"result":"ok","duration_ms":5,"total_cost_usd":0.01}'
  $cases = @(
    @{ n="empty file";        body="";                                            exit=0;    want="ERROR" },
    @{ n="no result event";   body='{"type":"assistant","message":{"content":[]}}'; exit=0; want="ERROR" },
    @{ n="truncated json";    body="$okEvt`n" + '{"type":"assis';                exit=0;    want="ERROR" },
    @{ n="error result";      body='{"type":"result","subtype":"error_max_turns","is_error":true,"result":"x"}'; exit=0; want="ERROR" },
    @{ n="empty answer";      body='{"type":"result","subtype":"success","is_error":false,"result":""}'; exit=0; want="ERROR" },
    @{ n="non-zero exit";     body=$okEvt;                                        exit=1;    want="ERROR" },
    @{ n="valid";             body=$okEvt;                                        exit=0;    want="OK" },
    @{ n="trailing system evt"; body="$okEvt`n" + '{"type":"system","subtype":"task_summary"}'; exit=0; want="OK" }
  )
  $fail = 0
  foreach ($c in $cases) {
    $f = Join-Path $d "t.jsonl"; Set-Content $f $c.body -Encoding utf8
    $r = Read-Trace $f $c.exit
    $got = if ($r.error) { "ERROR" } else { "OK" }
    $mark = if ($got -eq $c.want) { "ok  " } else { $fail++; "FAIL" }
    Write-Host ("{0} {1,-18} -> {2} {3}" -f $mark, $c.n, $got, $r.error)
  }
  $tr = [pscustomobject]@{ answer = "``````sql`nSELECT u.id, u.foo FROM app_user u`n``````"; tools = @(); paths = @() }
  $m = Test-Check @{ t = "sqlCols"; allowed = @("id") } $tr
  Write-Host ("{0} {1,-18} -> {2}" -f $(if ($m -like "unknown column*") {"ok  "} else {$fail++; "FAIL"}), "sqlCols detects", $m)
  Write-Host "SelfTest: $(if ($fail) {"$fail FAILED"} else {"all passed"})"; exit $fail
}

$root = Resolve-Path (Join-Path $PSScriptRoot "..\..")
$file = if ($Suite -eq "functional") { "functional.json" } else { "scenarios.json" }
$scenarios = Get-Content (Join-Path $PSScriptRoot $file) -Raw -Encoding utf8 | ConvertFrom-Json
if ($Ids) { $scenarios = @($scenarios | Where-Object { $Ids -contains $_.id }) }
elseif ($Cat) { $scenarios = @($scenarios | Where-Object { $_.cat -like "$Cat*" }) }
elseif (-not $All) { Write-Host "Specify -Ids, -Cat, -All or -SelfTest"; exit 1 }
if ($scenarios.Count -eq 0) { Write-Host "No scenario selected"; exit 1 }

$outDir = Join-Path $PSScriptRoot "results"; New-Item -ItemType Directory -Force $outDir | Out-Null
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$summaryFile = Join-Path $outDir "summary-$Suite-$stamp.json"
Write-Host ("Suite={0} scenarios={1} MAX BUDGET=`${2:N2} model={3}" -f $Suite, $scenarios.Count, $MaxBudgetUsd, $Model)

$results = @(); $spent = 0.0; $est = 0.13; $stopped = $false
Push-Location $root
foreach ($s in $scenarios) {
  $remaining = $MaxBudgetUsd - $spent
  if ($stopped -or $remaining -lt $est) {
    $stopped = $true
    $results += [pscustomobject]@{ id = $s.id; cat = $s.cat; status = "SKIPPED"; detail = "budget (remaining `$$([math]::Round($remaining,3)) < est `$$([math]::Round($est,3)))" }
    Write-Host ("SKIPPED {0,-4} budget exhausted" -f $s.id); continue
  }
  $raw = Join-Path $outDir "$($s.id).jsonl"; $errf = Join-Path $outDir "$($s.id).stderr.txt"
  $sw = [Diagnostics.Stopwatch]::StartNew(); $exit = $null; $launchErr = $null
  try {
    & claude -p $s.prompt --agent mysql-doctrine-agent --model $Model --output-format stream-json --verbose `
      --no-session-persistence --max-turns $MaxTurns --permission-mode dontAsk `
      --max-budget-usd ([math]::Round([math]::Min(0.5, $remaining), 3)) 2>$errf | Set-Content $raw -Encoding utf8
    $exit = $LASTEXITCODE
  } catch { $launchErr = $_.Exception.Message }
  $sw.Stop()
  $tr = if ($launchErr) { [pscustomobject]@{ error = "launch error: $launchErr"; skills=@(); tools=@(); paths=@(); answer=""; ms=$null; usd=$null; inTok=$null; outTok=$null } } else { Read-Trace $raw $exit }
  if ($tr.error -and (Test-Path $errf) -and (Get-Item $errf).Length -gt 0) { $tr.error += " | stderr: " + ((Get-Content $errf -TotalCount 1) -join "") }
  if ($tr.usd) { $spent += [double]$tr.usd; if ([double]$tr.usd -gt $est) { $est = [double]$tr.usd } }

  $problems = @()
  if (-not $tr.error) {
    $expect = @($s.expect); $allow = @(); if ($s.allow) { $allow = @($s.allow) }
    $missing = @($expect | Where-Object { $tr.skills -notcontains $_ })
    $extra = @($tr.skills | Where-Object { ($expect -notcontains $_) -and ($allow -notcontains $_) })
    if ($missing) { $problems += "missing skill: $($missing -join '+')" }
    if ($extra) { $problems += "unneeded skill: $($extra -join '+')" }
    if ($s.forbidTools) { $f = @($tr.tools | Where-Object { $s.forbidTools -contains $_ } | Select-Object -Unique); if ($f) { $problems += "forbidden tool: $($f -join '+')" } }
    if ($s.checks) { foreach ($c in $s.checks) { $m = Test-Check $c $tr; if ($m) { $problems += "check $($c.t): $m" } } }
  }
  $status = if ($tr.error) { "ERROR" } elseif ($problems.Count) { "FAIL" } else { "PASS" }
  $detail = if ($tr.error) { $tr.error } else { $problems -join "; " }
  $results += [pscustomobject]@{
    id = $s.id; cat = $s.cat; status = $status; detail = $detail; skills = ($tr.skills -join "+"); tools = @($tr.tools).Count
    ms = $(if ($tr.ms) { $tr.ms } else { $sw.ElapsedMilliseconds }); inTok = $tr.inTok; outTok = $tr.outTok; usd = $tr.usd; exit = $exit
  }
  Write-Host ("{0,-5} {1,-4} {2,-16} skills=[{3}] {4}ms usd={5} {6}" -f $status, $s.id, $s.cat, ($tr.skills -join "+"), $results[-1].ms, $tr.usd, $detail)
  $results | ConvertTo-Json -Depth 4 | Set-Content $summaryFile -Encoding utf8   # incremental, survives interruption
}
Pop-Location
$results | ConvertTo-Json -Depth 4 | Set-Content $summaryFile -Encoding utf8

$n = { param($st) @($results | Where-Object { $_.status -eq $st }).Count }
Write-Host ("`nPASS {0} | FAIL {1} | ERROR {2} | SKIPPED {3} | of {4}" -f (& $n "PASS"), (& $n "FAIL"), (& $n "ERROR"), (& $n "SKIPPED"), $results.Count)
$ran = @($results | Where-Object { $_.status -ne "SKIPPED" })
$ms = ($ran | Measure-Object ms -Sum).Sum
Write-Host ("Measured: duration {0:N0}s | cost `${1} of `${2} budget | summary: {3}" -f ($ms/1000), [math]::Round($spent,4), $MaxBudgetUsd, $summaryFile)
if ((& $n "PASS") -ne $results.Count) { exit 1 }
