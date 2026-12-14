# cli-mod completion/v1. Native PowerShell registration; no profile changes.
function Invoke-CliModCompletionV1 {
    param(
        [string]$Program,
        [string]$WordToComplete,
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )
    $ErrorActionPreference = 'Stop'
    # Standard native argument passing is required for literal quotes/empties.
    if ($PSNativeCommandArgumentPassing -ne 'Standard') { return }
    if ($CommandAst.Extent.Text.Length -gt 8192 -or $CommandAst.Redirections.Count -ne 0) { return }
    $elements = $CommandAst.CommandElements
    if ($elements.Count -eq 0 -or $elements.Count -gt 257) { return }
    if ($elements[0].Extent.Text -cne $Program) { return }

    $arguments = [System.Collections.Generic.List[string]]::new()
    $prefix = ''
    $hasCurrent = $false
    for ($i = 1; $i -lt $elements.Count; $i++) {
        $element = $elements[$i]
        if ($element.Extent.StartOffset -gt $CursorPosition) { break }
        if ($element.Extent.EndOffset -gt $CursorPosition) { return }
        $raw = $element.Extent.Text
        if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
            if ($element.StringConstantType -notin @('BareWord','SingleQuoted','DoubleQuoted')) { return }
            $value = $element.Value
            # Do not infer expansion-dependent paths or unfinished escapes.
            if ($element.StringConstantType -eq 'BareWord' -and
                ($raw -match '^[~@]' -or $raw -match '[*?{}\[\]]' -or $raw.EndsWith([string][char]96))) { return }
        } elseif ($element -is [System.Management.Automation.Language.CommandParameterAst]) {
            if ($element.Argument -ne $null -or $raw -cnotmatch '^--?$|^--?[A-Za-z][A-Za-z0-9_-]*$') { return }
            $value = $raw
        } elseif ($element -is [System.Management.Automation.Language.ConstantExpressionAst] -and
                  $raw -cmatch '^[0-9]+$') {
            # Native decimal arguments retain spelling (including leading zeros).
            $value = $raw
        } else {
            return
        }
        if ($value -ceq '--%' -or $value -match '[\x00-\x1f\x7f-\x9f\u2028\u2029]') { return }
        if ($element.Extent.EndOffset -eq $CursorPosition) {
            $prefix = $value
            $hasCurrent = $true
            break
        }
        $arguments.Add($value)
    }
    if (-not $hasCurrent -and $WordToComplete.Length -ne 0) { return }
    if ($arguments.Count -ge 256) { return }

    # Resolve the actual command; never run a function, alias or script.
    $process = $null
    $deadline = $null
    $started = $false
    $response = $null
    try {
        $application = Get-Command -Name $Program -ErrorAction Stop
        if ($application.CommandType -ne 'Application') { return }
        $info = [System.Diagnostics.ProcessStartInfo]::new()
        $location = Get-Location
        if ($location.Provider.Name -ne 'FileSystem') { return }
        $info.FileName = $application.Source
        $info.WorkingDirectory = $location.ProviderPath
        $info.UseShellExecute = $false
        $info.RedirectStandardInput = $true
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $info.ArgumentList.Add('__cli_complete_v1')
        foreach ($argument in $arguments) { $info.ArgumentList.Add($argument) }
        $info.ArgumentList.Add($prefix)

        $process = [System.Diagnostics.Process]::new()
        $process.StartInfo = $info
        $deadline = [System.Threading.CancellationTokenSource]::new(3000)
        $started = $process.Start()
        if (-not $started) { return }
        $process.StandardInput.Close()
        # Discard stderr without collecting it. Bound stdout by bytes and
        # require successful EOF and exit before publishing any candidates.
        $discard = $process.StandardError.BaseStream.CopyToAsync([System.IO.Stream]::Null, $deadline.Token)
        $bytes = [byte[]]::new(65537)
        $used = 0
        while ($used -lt $bytes.Length) {
            $n = $process.StandardOutput.BaseStream.ReadAsync($bytes, $used, $bytes.Length - $used, $deadline.Token).GetAwaiter().GetResult()
            if ($n -eq 0) { break }
            $used += $n
        }
        if ($used -gt 65536) { return }
        [void]$process.WaitForExitAsync($deadline.Token).GetAwaiter().GetResult()
        [void]$discard.GetAwaiter().GetResult()
        if ($process.ExitCode -ne 0 -or $used -eq 0) { return }
        $response = [System.Text.UTF8Encoding]::new($false, $true).GetString($bytes, 0, $used)
    } catch {
        return
    } finally {
        if ($null -ne $deadline) { $deadline.Cancel() }
        if ($null -ne $process) {
            if ($started -and -not $process.HasExited) {
                try { $process.Kill($true); [void]$process.WaitForExit(500) } catch {}
            }
            $process.Dispose()
        }
        if ($null -ne $deadline) { $deadline.Dispose() }
    }
    if (-not $response.EndsWith([string][char]10)) { return }
    $rows = $response.Substring(0, $response.Length - 1).Split([char]10)
    if ($rows.Count -gt 256) { return }

    $results = [System.Collections.Generic.List[System.Management.Automation.CompletionResult]]::new()
    foreach ($row in $rows) {
        if ($row -cnotmatch '^([^\x00-\x1f\x7f-\x9f\u2028\u2029]+)\t([^\x00-\x1f\x7f-\x9f\u2028\u2029]*)$') { return }
        $value = $Matches[1]
        $description = $Matches[2]
        # PowerShell interprets even a quoted --% as a stop-parsing marker.
        if ($value -ceq '--%') { continue }
        if ($value -cmatch '^[A-Za-z0-9_-]+$') {
            $insertion = $value
        } else {
            $insertion = "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($value) + "'"
        }
        if ($description.Length -eq 0) { $description = $value }
        $results.Add([System.Management.Automation.CompletionResult]::new($insertion, $value, 'ParameterValue', $description))
    }
    $results
}
