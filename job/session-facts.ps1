# facts about the prompt that the hook leaves behind
param($Root, $ProfileFile)
. $ProfileFile
$c = Get-Command prompt
"CommandType={0} ModuleName=[{1}] ScriptBlock.Module=[{2}]" -f $c.CommandType, $c.ModuleName, $c.ScriptBlock.Module
"global originalPrompt holds the saved prompt: [{0}]" -f ("$originalPrompt".Trim())
"the prompt text holds the marker {0} time(s)" -f ([regex]::Matches("$function:prompt", 'vfoxPromptHook')).Count
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
"strict mode, prompt draws: [{0}]" -f (prompt)
