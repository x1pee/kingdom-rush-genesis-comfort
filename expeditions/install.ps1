param(
    [Parameter(Mandatory=$true)][string]$GameDirectory,
    [ValidateRange(0,4)][int]$Difficulty=0
)
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$GameDirectory=(Resolve-Path -LiteralPath $GameDirectory).Path
$exe=Join-Path $GameDirectory 'Kingdom Rush Genesis.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Game executable not found" }
$src=Join-Path $env:APPDATA 'kingdom_rush_genesis'
$script=Join-Path $root 'build\GenesisComfort.lua'
if (!(Get-Content -Encoding utf8 -LiteralPath $script -Raw).Contains('version="0.9.9"')) {throw "Run build.py first"}
$hash=(Get-FileHash -LiteralPath $script).Hash
$release=[IO.Path]::GetFullPath((Join-Path $root '..\outputs\Expeditions'))
$links=Join-Path $release 'Дополнительные миссии'
[IO.Directory]::CreateDirectory($links) | Out-Null
$settings=(Get-Content -Encoding utf8 -LiteralPath (Join-Path $src 'settings.lua') -Raw)
if ($settings -match '\["custom_script"\]\s*=') {
    $settings=$settings -replace '(\["custom_script"\]\s*=\s*)[^;\r\n]+','${1}"GenesisComfort"'
} else {
    $settings=([regex]'\{').Replace($settings,'{'+[Environment]::NewLine+'    ["custom_script"] = "GenesisComfort";',1)
}
if (!$settings.Contains('"GenesisComfort"')) {throw 'Could not configure the separate mod profile'}
$utf8=[Text.UTF8Encoding]::new($false)
$saveFiles=@(Get-ChildItem -LiteralPath $src -Filter 'slot_*.lua' -File)
if ($saveFiles.Count -lt 1) {throw 'No source profile'}
$campaign=Join-Path $env:APPDATA 'GenesisExpeditionsCampaign'
if ($Difficulty -eq 0) {
    $source=Join-Path $campaign 'slot_1.lua'
    if (!(Test-Path -LiteralPath $source)) { $source=($saveFiles|Sort-Object Name|Select-Object -First 1).FullName }
    $Difficulty=2
    if ([IO.File]::ReadAllText($source) -match '(?m)^\s*\["difficulty"\]\s*=\s*([1-4])\s*;') {
        $Difficulty=[int]$Matches[1]
    }
}
$tiers=@('1  Лёгкая','2  Обычная','3  Сложная','4  Невозможная')
$selector=Join-Path $release 'Выбор сложности'
$wsh=New-Object -ComObject WScript.Shell
function New-ExpeditionEntry([string]$label,[string]$identity,[int]$level,[string]$directory,[int]$tier=$Difficulty) {
    [IO.Directory]::CreateDirectory($directory)|Out-Null
    $location=Join-Path $directory ($label+'.lnk')
    $link=$wsh.CreateShortcut($location)
    $arguments="-identity $identity -custom_script GenesisComfort"
    if($level -gt 0){$arguments+=" -level $level -diff $tier"}
    $link.TargetPath=$exe
    $link.WorkingDirectory=$GameDirectory
    $link.Arguments=$arguments
    $link.IconLocation="$exe,0"
    $link.Description="Genesis Expeditions 0.9.9 | $label"
    if($level -gt 0){$link.Description+=" | "+$tiers[$tier-1]}
    $link.Save()
    $readback=$wsh.CreateShortcut($location)
    if($readback.TargetPath -ne $exe -or $readback.Arguments -ne $arguments -or $readback.WorkingDirectory -ne $GameDirectory) {throw "Shortcut failed $location"}
    Write-Output "$label $arguments"
    if($level -gt 0 -and $directory -in @($release,$links)){
        for($d=1;$d -le 4;$d++){
            $choice=Join-Path $selector $tiers[$d-1]
            New-ExpeditionEntry $label $identity $level $choice $d
        }
    }
}
foreach ($mode in @('Frontier','Campaign','Siege','FrontierPass')) {
    $identity='GenesisExpeditions'+$mode
    $dir=Join-Path $env:APPDATA $identity
    $marker=Join-Path $dir 'Expeditions.txt'
    if(Test-Path -LiteralPath $dir) {
        if((Get-Item -LiteralPath $dir -Force).Attributes -band [System.IO.FileAttributes]::ReparsePoint){throw 'Profile link refused'}
        if(!(Test-Path -LiteralPath $marker) -or (Get-Content -LiteralPath $marker -Raw) -ne $mode.ToLowerInvariant()){throw "Profile collision: $dir"}
    } else {
        [IO.Directory]::CreateDirectory($dir) | Out-Null
        [IO.File]::WriteAllText($marker,$mode.ToLowerInvariant(),$utf8)
        [IO.File]::WriteAllText((Join-Path $dir 'settings.lua'),$settings,$utf8)
        if (Test-Path -LiteralPath (Join-Path $src 'ComfortEdgeToEdge.txt') -PathType Leaf) {
            [IO.File]::WriteAllText((Join-Path $dir 'ComfortEdgeToEdge.txt'),'',$utf8)
        }
        foreach($save in $saveFiles) {Copy-Item -LiteralPath $save.FullName -Destination (Join-Path $dir $save.Name)}
    }
    $target=Join-Path $dir 'GenesisComfort.lua'
    if ((Test-Path -LiteralPath $target) -and (Get-Item -LiteralPath $target -Force).Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) {throw 'Script link refused'}
    Copy-Item -LiteralPath $script -Destination $target -Force
    if((Get-FileHash -LiteralPath $target).Hash -ne $hash){throw 'Script verification failed'}
    if ($mode -in @('Frontier','FrontierPass')) {
        $dst=Join-Path $dir 'assets'
        if ((Test-Path -LiteralPath $dst) -and (Get-Item -LiteralPath $dst -Force).Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) {throw 'Asset link refused'}
        [IO.Directory]::CreateDirectory($dst)|Out-Null
        foreach($name in 'mint.png','rift.png'){
            $source=Join-Path $root "assets\$name"
            $target=Join-Path $dst $name
            Copy-Item -LiteralPath $source -Destination $target -Force
            if((Get-FileHash -LiteralPath $source).Hash -ne (Get-FileHash -LiteralPath $target).Hash){throw 'Image verification failed'}
        }
        if ($mode -eq 'FrontierPass') {
            New-ExpeditionEntry 'Новый уровень 03' $identity 3 $release
        } else {
            New-ExpeditionEntry 'Новый уровень 01' $identity 3 $release
            New-ExpeditionEntry 'Новый уровень 02' $identity 6 $release
        }
    } elseif ($mode -eq 'Campaign'){
        New-ExpeditionEntry 'Кампания' $identity 0 $release
    } else {
        foreach ($mission in @(2,3,6,9,14,20,23)){
            New-ExpeditionEntry ('Миссия {0:00}' -f $mission) $identity $mission $links
        }
    }
}
$guide=Join-Path $release 'Начать здесь.txt'
if(!(Test-Path -LiteralPath $guide) -or (Get-FileHash -LiteralPath $guide).Hash -in @('B6A76B91A703265CF91B9D37C5742DB15416D6757E0589174E68FDB0D1020873','F9E2E45B4A3763D76C4A1EA3FAF64CDA1DCFB26926BB63D194D614B9E8EB284B','A545C55397827C0EFF5D98FC8588FBCFAA7FF999284F033A52F8571C3101E243','F658DAD06F2DCE036F67486A4F23D31D3FB42429319FACB646BB401AB265B866','19E76365D85EF6B5CE41283F300CD01380F00D228C538AA7A2D12F79FECD9EA8','902D4D15CA63F660E5C40FB916C186F89674601E4B73C97AC904F87A0A2FBAAD','431E8F00EB849E059BDD0B304F8C1070EF2FD34D0D424E2D6A8C4DEDD097B32C','5A4356349CACAFF7CF17A9A25F98F7B107709306B1701C3F2CF9823A55F3C9B9','159659B1354835D6B841433CBE41006BDE38722CC48FA124DD09B0033F1D0855','0934E351C6C1183043E06115378F3A63D3270654FC50C90A4670021C7D592210','44F1861C848A4D5E25CA49EFAC471E7B13F2C04C4BCDE2BA2E31A12D9002EA38','7DABA8598F3E4D4A858942D4F7D7C5406BB9634684E8F640C31E783EB795969F','6286C9C42794A7563DFC04F7FD19C0CC813324A6A51143B599E7AB070BDB85FA','94AD5865082109DFA031F626867B60C67E3CA3D0F5EEF85C1F3EE76C01F86A56','B4606F0E3A0C265BDA4F7E306A03FBA2340FF3796A5E64D1E932637FCE1D312B','FAAC3B4792EB84CC71F0745D28FF8411BC6F2B5A2BDC5AB0AF9F6040D9291BFB')){
    [IO.File]::WriteAllText($guide,[IO.File]::ReadAllText((Join-Path $root 'START-RU.txt')),[Text.UTF8Encoding]::new($true))
}
$display=$tiers[$Difficulty-1]
[IO.File]::WriteAllText((Join-Path $selector 'Как выбрать.txt'),"В кампании сложность меняется в самой игре. Для отдельного боя открой папку нужной сложности и дважды нажми ярлык. Быстрые ярлыки в основной папке и дополнительных миссиях используют параметр «$display», зафиксированный во время установки.",[Text.UTF8Encoding]::new($true))
Write-Output "Script SHA256 $hash"
