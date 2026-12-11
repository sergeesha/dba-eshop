# ЛР3. Ежедневный custom-дамп; расписание назначается отдельно.
[CmdletBinding(SupportsShouldProcess=$true)]
param(
    [ValidatePattern('^[A-Za-z0-9_]+$')][string]$Database='eshop',
    [string]$BackupDir='C:\backup\eshop\automatic',
    [ValidateRange(1,3650)][int]$RetainDays=14,
    [string]$PgBin='C:\Program Files\PostgreSQL\17\bin',
    [string]$Server='localhost',
    [ValidateRange(1,65535)][int]$Port=5432,
    [string]$User='postgres',
    [switch]$CleanupWhatIf
)
$ErrorActionPreference='Stop'
$dumpExe=Join-Path $PgBin 'pg_dump.exe'
$restoreExe=Join-Path $PgBin 'pg_restore.exe'
if (-not (Test-Path -LiteralPath $dumpExe -PathType Leaf) -or
    -not (Test-Path -LiteralPath $restoreExe -PathType Leaf)) {
    throw 'Не найдены штатные утилиты PostgreSQL.'
}
$root=[IO.Path]::GetFullPath($BackupDir).TrimEnd('\')
New-Item -ItemType Directory -Path $root -Force | Out-Null
$stamp=Get-Date -Format 'yyyyMMdd_HHmmss_fff'
$target=Join-Path $root "${Database}_auto_${stamp}.dump"
if (Test-Path -LiteralPath $target) { throw 'Файл назначения уже существует.' }
& $dumpExe -w -h $Server -p $Port -U $User -d $Database -Fc -f $target
if ($LASTEXITCODE -ne 0) { throw "pg_dump завершился с кодом $LASTEXITCODE; успех не подтверждён." }
if (-not (Test-Path -LiteralPath $target -PathType Leaf) -or
    (Get-Item -LiteralPath $target).Length -eq 0) { throw 'Дамп отсутствует или пуст.' }
& $restoreExe --list $target | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Оглавление нового дампа не читается; очистка отменена.' }

# Только файлы этого скрипта в одном выделенном каталоге, без рекурсии.
# Физические копии, WAL и дампы с другими именами не рассматриваются.
$cutoff=[DateTime]::UtcNow.AddDays(-$RetainDays)
$pattern='^'+[regex]::Escape($Database)+'_auto_\d{8}_\d{6}_\d{3}\.dump$'
$candidates=@(Get-ChildItem -LiteralPath $root -File | Where-Object {
    $_.Name -match $pattern -and $_.LastWriteTimeUtc -lt $cutoff -and $_.FullName -ne $target
})
Write-Output "Новый дамп проверен: $target ($( (Get-Item -LiteralPath $target).Length ) байт)."
Write-Output "Кандидатов очистки: $($candidates.Count); хранение: $RetainDays дней."
foreach ($candidate in $candidates) {
    $resolved=[IO.Path]::GetFullPath($candidate.FullName)
    if ([IO.Path]::GetDirectoryName($resolved) -ne $root) { throw 'Выход за границы каталога запрещён.' }
    & $restoreExe --list $resolved 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Непроверенный файл сохранён: $($candidate.Name)"
        continue
    }
    # Новый проверенный дамп должен оставаться доступен перед каждым удалением.
    if (-not (Test-Path -LiteralPath $target) -or (Get-Item -LiteralPath $target).Length -eq 0) {
        throw 'Нет актуальной новой копии; очистка остановлена.'
    }
    if ($CleanupWhatIf) { Write-Output "WhatIf: был бы удалён $($candidate.Name)" }
    elseif ($PSCmdlet.ShouldProcess($resolved,'Удалить устаревший проверенный автоматический дамп')) {
        Remove-Item -LiteralPath $resolved
    }
}
Write-Output "Готово: $target"
