# Among Us Log Parser with Point Breakout
# Output file
$outputFile = "c:\Program Files (x86)\Steam\steamapps\common\Among Us - SHI Tourney\BepInEx\ScoreOutput.txt"

$copyFile = "c:\Program Files (x86)\Steam\steamapps\common\Among Us - SHI Tourney\BepInEx\LogCopy.log"
# Path to the log file
$logPath = "c:\Program Files (x86)\Steam\steamapps\common\Among Us - SHI Tourney\BepInEx\LogOutput.log"

$log = Get-Content $logPath

# Data structures
$players = @{}
$tasks = @{}
$deaths = @{}
$votes = @()
$kills = @()
$points = @{}
$ejections = @()
$impostorEjections = @()
$crewmateEjections = @()
$gameStartTimes = @()
$gameEndTimes = @()
$meetingTimes = @()
$sabotageWin = $false

# Helper functions (same as before, omitted for brevity)
function Get-Role($line) {
    if ($line -match "PlayerControl\.RpcSetRole\](\w+) =>(\w+)") {
        $name = $matches[1]
        $role = $matches[2]
        return @{Name=$name; Role=$role}
    }
    return $null
}
function Get-Task($line) {
    if ($line -match "TaskComplete:(\w+)\((\w+)\)") {
        $name = $matches[1]
        $role = $matches[2]
        return @{Name=$name; Role=$role}
    }
    return $null
}
function Get-Kill($line) {
    if ($line -match "MurderPlayer\](\w+)\(Impostor\) => (\w+)\(Crewmate\)") {
        return @{Killer=$matches[1]; Victim=$matches[2]}
    }
    return $null
}
function Get-Vote($line) {
    if ($line -match "MeetingVoteManager\]投票: (\w+)\(\w+\) => (\w+)\(\w+\)") {
        return @{Voter=$matches[1]; Voted=$matches[2]}
    }
    return $null
}
function Get-Eject($line) {
    if ($line -match "MeetingVoteManager\]追放者: (\w+)\((\w+)\)") {
        return @{Ejected=$matches[1]; Role=$matches[2]}
    }
    return $null
}

# Parse log
foreach ($line in $log) {
    $roleInfo = Get-Role $line
    if ($roleInfo) {
        $players[$roleInfo.Name] = $roleInfo.Role
        if (-not $tasks.ContainsKey($roleInfo.Name)) { $tasks[$roleInfo.Name] = @() }
        continue
    }
    $taskInfo = Get-Task $line
    if ($taskInfo) { $tasks[$taskInfo.Name] += $line; continue }
    $killInfo = Get-Kill $line
    if ($killInfo) { $kills += $killInfo; $deaths[$killInfo.Victim] = $line; continue }
    $voteInfo = Get-Vote $line
    if ($voteInfo) { $votes += $voteInfo; continue }
}
foreach ($line in $log) {
    $ejectInfo = Get-Eject $line
    if ($ejectInfo) { $ejections += $ejectInfo }
}
foreach ($eject in $ejections) {
    $ejected = $eject.Ejected
    $ejectedRole = $players[$ejected]
    if ($ejectedRole -eq 'Impostor') { $impostorEjections += $eject }
    elseif ($ejectedRole -eq 'Crewmate') { $crewmateEjections += $eject }
}
foreach ($i in 0..($log.Count-1)) {
    if ($log[$i] -match '\[Phase\]-----------ゲーム開始-----------') { $gameStartTimes += $i }
    if ($log[$i] -match '\[Phase\]-----------ゲーム終了-----------') { $gameEndTimes += $i }
    if ($log[$i] -match '\[Phase\]------------会議開始------------') { $meetingTimes += $i }
    if ($log[$i] -match 'サボタージュ' -or $log[$i] -match 'sabotage' -or $log[$i] -match 'Win by sabotage') { $sabotageWin = $true }
}
$survivors = @{}
foreach ($player in $players.Keys) { $survivors[$player] = $true }
foreach ($victim in $deaths.Keys) { $survivors[$victim] = $false }
foreach ($eject in $ejections) { $survivors[$eject.Ejected] = $false }

# Calculate points and build output
$output = "Player Point Breakout:`n"
foreach ($player in $players.Keys) {
    $role = $players[$player]
    $points = 0
    $breakout = ""
    $deathLine = $deaths[$player]
    $taskLines = $tasks[$player]
    $beforeDeath = 0; $afterDeath = 0
    foreach ($t in $taskLines) {
        if ($deathLine -and ($log.IndexOf($t) -lt $log.IndexOf($deathLine))) { $beforeDeath++ } else { $afterDeath++ }
    }
    $wasEjected = $false; $wrongfulEject = $false; $ejectTime = $null
    foreach ($eject in $ejections) {
        if ($eject.Ejected -eq $player) {
            $wasEjected = $true
            $ejectTime = ((0..($log.Count-1)) | Where-Object { $log[$_] -match "追放者: $player" } | Select-Object -First 1)
            if ($players[$player] -eq 'Crewmate') { $wrongfulEject = $true }
        }
    }
    $survived = $survivors[$player]
    $breakout += "Participation bonus: 25`n"; $points += 25
    if ($role -eq "Crewmate") {
        $baseSurvival = 50
        if ($wasEjected -and $wrongfulEject) {
            $breakout += "Wrongful ejection: -50 (lose base survival), +15 consolation`n"
            $points += 15
        } elseif ($survived) {
            $breakout += "Base survival bonus: 50`nSurviving to the end: 25`n"
            $points += 50 + 25
        } elseif (-not $wasEjected) {
            $breakout += "Base survival bonus: 50`n"
            $points += 50
        }
        if ($beforeDeath -gt 0) { $breakout += "Tasks completed while alive: $beforeDeath x 10 = " + ($beforeDeath*10) + "`n"; $points += $beforeDeath*10 }
        if ($afterDeath -gt 0) { $breakout += "Tasks completed as ghost: $afterDeath x 5 = " + ($afterDeath*5) + "`n"; $points += $afterDeath*5 }
        foreach ($eject in $impostorEjections) {
            $meetingVotes = $votes | Where-Object { $_.Voted -eq $eject.Ejected }
            $votedForImpostor = $meetingVotes | Where-Object { $_.Voter -eq $player } | Measure-Object | Select-Object -ExpandProperty Count
            if ($votedForImpostor -gt 0) { $breakout += "Correctly voted out impostor: 100`n"; $points += 100 }
        }
        foreach ($meetingTime in $meetingTimes) {
            foreach ($eject in $impostorEjections) {
                $ejectTimeIdx = ((0..($log.Count-1)) | Where-Object { $log[$_] -match "追放者: $($eject.Ejected)" } | Select-Object -First 1)
                if ($null -ne $ejectTimeIdx -and ($ejectTimeIdx -ge $meetingTime) -and ($ejectTimeIdx -le ($meetingTime + 20))) {
                    $breakout += "Emergency meeting led to impostor ejection: 75`n"; $points += 75 }
            }
        }
        foreach ($eject in $crewmateEjections) {
            $meetingVotes = $votes | Where-Object { $_.Voted -eq $eject.Ejected }
            $votedForCrewmate = $meetingVotes | Where-Object { $_.Voter -eq $player } | Measure-Object | Select-Object -ExpandProperty Count
            if ($votedForCrewmate -gt 0) { $breakout += "Voted out innocent crewmate: -30`n"; $points -= 30 }
        }
        $gameStart = ($gameStartTimes | Where-Object { $_ -le ($log.IndexOf($deathLine) -as [int]) } | Select-Object -Last 1)
        if ($deathLine) {
            if ($gameStart -and (($log.IndexOf($deathLine) - $gameStart) -lt 40)) { $breakout += "Early death: -20`n"; $points -= 20 }
        } elseif ($wasEjected -and $ejectTime) {
            if ($gameStart -and (($ejectTime - $gameStart) -lt 40)) { $breakout += "Early ejection: -20`n"; $points -= 20 }
        }
        if ($survived) { $breakout += "Team victory while alive: 50`n"; $points += 50 }
    }
    if ($role -eq "Impostor") {
        $breakout += "Base win bonus: 200`n"; $points += 200
        $killCount = ($kills | Where-Object { $_.Killer -eq $player }).Count
        if ($killCount -gt 0) { $breakout += "Kills: $killCount x 10 = " + ($killCount*10) + "`n"; $points += $killCount*10 }
        if ($crewmateEjections.Count -gt 0) { $breakout += "Crewmate ejected: $($crewmateEjections.Count) x 40 = " + ($crewmateEjections.Count*40) + "`n"; $points += $crewmateEjections.Count*40 }
        if ($sabotageWin) { $breakout += "Won by sabotage: 50`n"; $points += 50 }
        if ($survived) { $breakout += "Team victory while alive: 50`n"; $points += 50 }
    }
    $output += "`n$player ($role):`n$breakout`nTotal: $points`n"
}
Set-Content -Path $outputFile -Value $output

Write-Host "Point breakout written to $outputFile"

Start-Sleep -Seconds 3

Write-Host "Copying log file to $copyFile..."

Copy-Item -Path $logPath -Destination $copyFile

Start-Sleep -Seconds 3

Write-Host "Clearing log file for new game..."

Remove-Item -Path $logPath

Read-Host -Prompt "Press any key to finish."