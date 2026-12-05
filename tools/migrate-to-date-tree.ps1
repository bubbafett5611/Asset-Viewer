<#
.SYNOPSIS
  One-time migration of the old image libraries into the Darkroom date tree
  (DEST\YYYY-MM\DD\name.ext, date = file modified time). See docs/darkroom-design.md,
  "One-time migration".

.DESCRIPTION
  Modes:
    Plan          Dry run. Writes plan.csv (source -> destination) and summary.txt to -OutDir.
                  Touches nothing.
    Run           Executes exactly the rows of -PlanCsv. Appends every completed step to
                  -UndoLog as it happens. Same-volume files are moved; cross-volume files are
                  copied, verified (size + SHA-256), then the source is deleted. Never overwrites.
                  Afterwards removes source folders left empty (also logged).
    Undo          Reverses -UndoLog in reverse order (same safety rules: never overwrites,
                  cross-volume = copy/verify/delete).
    RecycleTrash  Sends each source's .asset_viewer_trash folder to the Windows Recycle Bin.

  Media files: .png .jpg .jpeg .webp .gif .mp4 .webm .mov. Everything else (json, sqlite, zip,
  png~, ...) is a leftover: listed, never moved. Folders named .asset_viewer_trash and
  .asset_viewer_reports are skipped by Plan.

.EXAMPLE
  .\migrate-to-date-tree.ps1 -Mode Plan -OutDir F:\migration
  .\migrate-to-date-tree.ps1 -Mode Run  -PlanCsv F:\migration\plan.csv -UndoLog F:\migration\undo.csv
  .\migrate-to-date-tree.ps1 -Mode Undo -UndoLog F:\migration\undo.csv
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Plan', 'Run', 'Undo', 'RecycleTrash')][string]$Mode,
    [string[]]$Sources = @('C:\StabilityMatrix\Data\Images\Text2Img', 'D:\Media\Images\Old Comfy Images'),
    [string]$Dest = 'C:\Users\birch\AppData\Local\Comfy-Desktop\ComfyUI-Shared\output',
    [string]$OutDir,
    [string]$PlanCsv,
    [string]$UndoLog
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$MediaExt = @('.png', '.jpg', '.jpeg', '.webp', '.gif', '.mp4', '.webm', '.mov')
$SkipDirs = @('.asset_viewer_trash', '.asset_viewer_reports')
$UndoHeader = 'Time,Action,Source,Destination,Size,Sha256'

function Get-Volume([string]$path) { [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($path)).ToUpperInvariant() }

function Get-Sha256([string]$path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $fs = [IO.File]::OpenRead($path)
    try { [BitConverter]::ToString($sha.ComputeHash($fs)).Replace('-', '') } finally { $fs.Dispose(); $sha.Dispose() }
}

function Test-Skipped([string]$fullPath, [string]$root) {
    $rel = $fullPath.Substring($root.TrimEnd('\').Length).TrimStart('\')
    foreach ($part in $rel.Split('\')) { if ($SkipDirs -contains $part) { return $true } }
    return $false
}

function Get-Sum($items, [string]$prop) {
    [long]$t = 0
    if ($null -ne $items) { foreach ($x in $items) { if ($null -ne $x) { $t += [long]($x.$prop) } } }
    return $t
}

function ConvertTo-CsvField([string]$s) { '"' + $s.Replace('"', '""') + '"' }

# Moves one file without ever overwriting. Same volume: rename. Cross volume: copy, verify
# size + SHA-256, restore timestamps, then delete the source. Returns the hash ('' for renames).
function Move-FileSafe([string]$src, [string]$dst) {
    if ([IO.File]::Exists($dst)) { throw "Destination exists, refusing to overwrite: $dst" }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
    if ((Get-Volume $src) -eq (Get-Volume $dst)) {
        [IO.File]::Move($src, $dst)   # throws if $dst exists
        return ''
    }
    $info = Get-Item -LiteralPath $src -Force
    $srcHash = Get-Sha256 $src
    $copied = $false
    try {
        [IO.File]::Copy($src, $dst, $false)   # $false = never overwrite
        $copied = $true
        $out = Get-Item -LiteralPath $dst -Force
        $out.CreationTime = $info.CreationTime
        $out.LastWriteTime = $info.LastWriteTime
        $dstHash = Get-Sha256 $dst
        if ($out.Length -ne $info.Length -or $dstHash -ne $srcHash) { throw "Verify failed (size or hash differ): $src -> $dst" }
    } catch {
        # Only remove our own partial copy, never a file that was there before.
        if ($copied -and [IO.File]::Exists($src)) { [IO.File]::Delete($dst) }
        throw
    }
    [IO.File]::Delete($src)
    return $srcHash
}

function Open-UndoWriter([string]$path) {
    $isNew = -not [IO.File]::Exists($path)
    $w = New-Object IO.StreamWriter($path, $true, (New-Object Text.UTF8Encoding($false)))
    $w.AutoFlush = $true
    if ($isNew) { $w.WriteLine($UndoHeader) }
    return $w
}

function Write-UndoRow($w, [string]$action, [string]$src, [string]$dst, $size, [string]$hash) {
    $w.WriteLine(((Get-Date -Format 'o'), $action, (ConvertTo-CsvField $src), (ConvertTo-CsvField $dst), $size, $hash) -join ',')
}

function Remove-EmptyDirs([string]$root, $w) {
    $removed = 0
    $dirs = Get-ChildItem -LiteralPath $root -Recurse -Directory -Force |
        Where-Object { -not (Test-Skipped $_.FullName $root) -and ($SkipDirs -notcontains $_.Name) } |
        Sort-Object { $_.FullName.Length } -Descending
    foreach ($d in $dirs) {
        if (-not (Get-ChildItem -LiteralPath $d.FullName -Force | Select-Object -First 1)) {
            [IO.Directory]::Delete($d.FullName)
            if ($w) { Write-UndoRow $w 'rmdir' $d.FullName '' '' '' }
            $removed++
        }
    }
    return $removed
}

switch ($Mode) {

    'Plan' {
        if (-not $OutDir) { throw '-OutDir is required for Plan.' }
        [void][IO.Directory]::CreateDirectory($OutDir)
        $Dest = [IO.Path]::GetFullPath($Dest)

        $media = New-Object System.Collections.Generic.List[object]
        $leftovers = New-Object System.Collections.Generic.List[object]
        $trash = [ordered]@{}
        foreach ($root in $Sources) {
            $root = [IO.Path]::GetFullPath($root).TrimEnd('\')
            if (-not [IO.Directory]::Exists($root)) { throw "Source not found: $root" }
            $trashDir = Join-Path $root '.asset_viewer_trash'
            $trash[$root] = @(if ([IO.Directory]::Exists($trashDir)) { Get-ChildItem -LiteralPath $trashDir -Recurse -File -Force })
            foreach ($f in Get-ChildItem -LiteralPath $root -Recurse -File -Force) {
                if (Test-Skipped $f.FullName $root) {
                    if (-not $f.FullName.Contains('\.asset_viewer_trash\')) { $leftovers.Add([pscustomobject]@{ Root = $root; File = $f }) }
                    continue
                }
                if ($MediaExt -contains $f.Extension.ToLowerInvariant()) { $media.Add([pscustomobject]@{ Root = $root; File = $f }) }
                else { $leftovers.Add([pscustomobject]@{ Root = $root; File = $f }) }
            }
        }

        # Oldest file keeps the plain name; later same-name files in the same day folder get " (2)", " (3)", ...
        $taken = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        if ([IO.Directory]::Exists($Dest)) { foreach ($e in Get-ChildItem -LiteralPath $Dest -Recurse -File -Force) { [void]$taken.Add($e.FullName) } }
        $rows = New-Object System.Collections.Generic.List[object]
        foreach ($m in ($media | Sort-Object { $_.File.LastWriteTime }, { $_.File.FullName })) {
            $f = $m.File
            $dir = Join-Path $Dest ($f.LastWriteTime.ToString('yyyy-MM') + '\' + $f.LastWriteTime.ToString('dd'))
            $base = [IO.Path]::GetFileNameWithoutExtension($f.Name); $ext = $f.Extension
            $target = Join-Path $dir $f.Name; $n = 1
            while ($taken.Contains($target)) { $n++; $target = Join-Path $dir "$base ($n)$ext" }
            [void]$taken.Add($target)
            $rows.Add([pscustomobject]@{
                Source      = $f.FullName
                Destination = $target
                Size        = $f.Length
                Modified    = $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
                Renamed     = if ($n -gt 1) { 'yes' } else { '' }
                Method      = if ((Get-Volume $f.FullName) -eq (Get-Volume $target)) { 'move' } else { 'copy-verify-delete' }
            })
        }
        $planPath = Join-Path $OutDir 'plan.csv'
        $rows | Export-Csv -LiteralPath $planPath -NoTypeInformation -Encoding UTF8

        $sb = New-Object Text.StringBuilder
        $line = { param($s) [void]$sb.AppendLine($s) }
        & $line "Darkroom migration dry run - $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
        & $line "Destination: $Dest"
        & $line ''
        & $line ('Files to move: {0:N0} ({1:N1} GB)' -f $rows.Count, ((Get-Sum $rows 'Size') / 1GB))
        foreach ($root in $trash.Keys) {
            $r = @($rows | Where-Object { $_.Source.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase) })
            & $line ('  {0}: {1:N0} files, {2:N1} GB, {3}' -f $root, $r.Count, ((Get-Sum $r 'Size') / 1GB), $(if ($r.Count) { $r[0].Method } else { '-' }))
        }
        & $line ''
        & $line 'By type:'
        foreach ($g in $rows | Group-Object { [IO.Path]::GetExtension($_.Source).ToLowerInvariant() } | Sort-Object Count -Descending) { & $line ('  {0,-6} {1,6:N0}' -f $g.Name, $g.Count) }
        & $line ''
        & $line 'By month:'
        foreach ($g in $rows | Group-Object { $_.Modified.Substring(0, 7) } | Sort-Object Name) { & $line ('  {0}  {1,6:N0}' -f $g.Name, $g.Count) }
        $ren = @($rows | Where-Object Renamed)
        & $line ''
        & $line ('Renamed because of name collisions: {0:N0} (see Renamed column in plan.csv)' -f $ren.Count)
        foreach ($r in $ren | Select-Object -First 10) { & $line ('  {0}  ->  {1}' -f $r.Source, $r.Destination) }
        if ($ren.Count -gt 10) { & $line '  ...' }
        & $line ''
        foreach ($root in $trash.Keys) {
            & $line ('Old viewer trash ({0}\.asset_viewer_trash): {1:N0} files, {2:N0} MB -> Recycle Bin (separate step, RecycleTrash)' -f $root, $trash[$root].Count, ((Get-Sum $trash[$root] 'Length') / 1MB))
        }
        & $line ''
        & $line ('Leftovers that stay where they are: {0}' -f $leftovers.Count)
        foreach ($l in $leftovers) { & $line ('  {0}  ({1:N0} bytes)' -f $l.File.FullName, $l.File.Length) }
        & $line ''
        & $line 'Folders left empty after the move are removed (logged in the undo log).'
        $summaryPath = Join-Path $OutDir 'summary.txt'
        [IO.File]::WriteAllText($summaryPath, $sb.ToString(), (New-Object Text.UTF8Encoding($false)))
        $sb.ToString()
        "Plan:    $planPath"
        "Summary: $summaryPath"
    }

    'Run' {
        if (-not $PlanCsv -or -not $UndoLog) { throw '-PlanCsv and -UndoLog are required for Run.' }
        $rows = @(Import-Csv -LiteralPath $PlanCsv)
        $w = Open-UndoWriter $UndoLog
        $moved = 0; $already = 0; $problems = New-Object System.Collections.Generic.List[string]
        try {
            $i = 0
            foreach ($r in $rows) {
                $i++
                if ($i % 100 -eq 0) { Write-Progress -Activity 'Migrating' -Status "$i / $($rows.Count)" -PercentComplete (100 * $i / $rows.Count) }
                $srcExists = [IO.File]::Exists($r.Source); $dstExists = [IO.File]::Exists($r.Destination)
                if (-not $srcExists -and $dstExists -and (Get-Item -LiteralPath $r.Destination -Force).Length -eq [long]$r.Size) { $already++; continue }  # done in an earlier, interrupted run
                if (-not $srcExists) { $problems.Add("Source missing: $($r.Source)"); continue }
                if ($dstExists) { $problems.Add("Destination exists, skipped: $($r.Destination)"); continue }
                $len = (Get-Item -LiteralPath $r.Source -Force).Length
                if ($len -ne [long]$r.Size) { $problems.Add("Size changed since dry run, skipped: $($r.Source)"); continue }
                try {
                    $hash = Move-FileSafe $r.Source $r.Destination
                    Write-UndoRow $w $(if ($hash) { 'copy-verify-delete' } else { 'move' }) $r.Source $r.Destination $len $hash
                    $moved++
                } catch { $problems.Add("FAILED $($r.Source): $($_.Exception.Message)") }
            }
            Write-Progress -Activity 'Migrating' -Completed
            $roots = $rows | ForEach-Object { $s = $_.Source; $Sources | Where-Object { $s.StartsWith($_.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) } } | Sort-Object -Unique
            $rmd = 0; foreach ($root in $roots) { $rmd += Remove-EmptyDirs $root $w }
        } finally { $w.Dispose() }
        'Planned: {0:N0}  Moved now: {1:N0}  Already done earlier: {2:N0}  Problems: {3:N0}  Empty folders removed: {4:N0}' -f $rows.Count, $moved, $already, $problems.Count, $rmd
        $problems
        "Undo log: $UndoLog"
        if ($problems.Count) { exit 1 }
    }

    'Undo' {
        if (-not $UndoLog) { throw '-UndoLog is required for Undo.' }
        $rows = @(Import-Csv -LiteralPath $UndoLog)
        [array]::Reverse($rows)
        $restored = 0; $problems = New-Object System.Collections.Generic.List[string]
        foreach ($r in $rows) {
            if ($r.Action -eq 'rmdir') { [void][IO.Directory]::CreateDirectory($r.Source); continue }
            if ([IO.File]::Exists($r.Source)) { $problems.Add("Original path occupied, skipped: $($r.Source)"); continue }
            if (-not [IO.File]::Exists($r.Destination)) { $problems.Add("Migrated file missing: $($r.Destination)"); continue }
            try { [void](Move-FileSafe $r.Destination $r.Source); $restored++ }
            catch { $problems.Add("FAILED $($r.Destination): $($_.Exception.Message)") }
        }
        # Remove the day and month folders the migration filled, if undo left them empty.
        $days = @($rows | Where-Object { $_.Destination } | ForEach-Object { Split-Path $_.Destination } | Sort-Object -Unique)
        $months = @($days | ForEach-Object { Split-Path $_ } | Sort-Object -Unique)
        foreach ($d in $days + $months) {
            if ([IO.Directory]::Exists($d) -and -not (Get-ChildItem -LiteralPath $d -Force | Select-Object -First 1)) { [IO.Directory]::Delete($d) }
        }
        'Restored: {0:N0}  Problems: {1:N0}' -f $restored, $problems.Count
        $problems
        if ($problems.Count) { exit 1 }
    }

    'RecycleTrash' {
        Add-Type -AssemblyName Microsoft.VisualBasic
        foreach ($root in $Sources) {
            $t = Join-Path $root '.asset_viewer_trash'
            if (-not [IO.Directory]::Exists($t)) { "No trash folder: $t"; continue }
            $n = @(Get-ChildItem -LiteralPath $t -Recurse -File -Force).Count
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($t,
                [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
                [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
            "Sent to Recycle Bin: $t ($n files)"
        }
    }
}
