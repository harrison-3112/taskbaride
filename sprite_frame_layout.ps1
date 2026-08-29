function Get-CanonicalSpriteFrameFiles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$directory,
        [Parameter(Mandatory=$true)]
        [int]$expectedCount
    )

    $targetDir = $directory
    if (-not [System.IO.Path]::IsPathRooted($targetDir)) {
        $targetDir = Join-Path (Get-Location) $directory
    }

    if (-not (Test-Path $targetDir)) {
        return [PSCustomObject]@{
            Directory = $directory
            Exists = $false
            FoundCount = 0
            ExpectedCount = $expectedCount
            IsComplete = $false
            MissingFrames = (1..$expectedCount | ForEach-Object { "{0:D2}.png" -f $_ })
        }
    }

    $missing = @()
    for ($i = 1; $i -le $expectedCount; $i++) {
        $frameName = "{0:D2}.png" -f $i
        $framePath = Join-Path $targetDir $frameName
        if (-not (Test-Path $framePath)) {
            $missing += $frameName
        }
    }

    $foundCount = $expectedCount - $missing.Count
    $isComplete = ($missing.Count -eq 0)

    return [PSCustomObject]@{
        Directory = $directory
        Exists = $true
        FoundCount = $foundCount
        ExpectedCount = $expectedCount
        IsComplete = $isComplete
        MissingFrames = $missing
    }
}
