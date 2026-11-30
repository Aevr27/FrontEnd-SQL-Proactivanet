# Summarize actual plans from a sqlcmd/SSMS text output (or a folder of .sqlplan files).
# Usage: analizar_planes.ps1 <file-or-folder>
param([string]$Ruta)
$ErrorActionPreference = 'Stop'
$textos = @()
if (Test-Path $Ruta -PathType Container) {
    $textos = Get-ChildItem $Ruta -Filter *.sqlplan | Sort-Object Name | ForEach-Object { @{N = $_.Name; X = [IO.File]::ReadAllText($_.FullName)} }
} else {
    $all = [IO.File]::ReadAllText($Ruta)
    $k = 0
    $textos = [regex]::Matches($all, '<ShowPlanXML[\s\S]*?</ShowPlanXML>') | ForEach-Object { $k++; @{N = "plan$k"; X = $_.Value} }
}
foreach ($t in $textos) {
    $x = [xml]$t.X
    $ns = New-Object Xml.XmlNamespaceManager($x.NameTable)
    $ns.AddNamespace('p', 'http://schemas.microsoft.com/sqlserver/2004/07/showplan')
    foreach ($st in $x.SelectNodes('//p:StmtSimple', $ns)) {
        $qp = $st.SelectSingleNode('p:QueryPlan', $ns)
        if (-not $qp) { continue }
        $qts = $qp.SelectSingleNode('p:QueryTimeStats', $ns)
        $mg = $qp.SelectSingleNode('p:MemoryGrantInfo', $ns)
        $txt = $st.StatementText; if ($txt.Length -gt 110) { $txt = $txt.Substring(0, 110) + '...' }
        Write-Output ""
        Write-Output "######## $($t.N): $txt"
        Write-Output ("  CPU={0}ms Elapsed={1}ms UdfCpu={2} UdfElapsed={3} DOP={4} NonParallelPlanReason={5} CE={6} Compile={7}ms/{8}ms Optimization={9}" -f `
            $qts.CpuTime, $qts.ElapsedTime, $qts.UdfCpuTime, $qts.UdfElapsedTime, $qp.DegreeOfParallelism, $qp.NonParallelPlanReason,
            $st.CardinalityEstimationModelVersion, $qp.CompileCPU, $qp.CompileTime, $st.StatementOptmEarlyAbortReason)
        if ($mg) { Write-Output ("  MemoryGrant KB: requested={0} granted={1} maxUsed={2} desired={3} wait={4}ms" -f $mg.RequestedMemory, $mg.GrantedMemory, $mg.MaxUsedMemory, $mg.DesiredMemory, $mg.GrantWaitTime) }
        $w = $qp.SelectSingleNode('p:Warnings', $ns); if ($w) { Write-Output ("  PLAN WARNINGS: " + $w.OuterXml) }
        foreach ($op in $qp.SelectNodes('.//p:RelOp', $ns)) {
            $rt = $op.SelectNodes('p:RunTimeInformation/p:RunTimeCountersPerThread', $ns)
            $act = 0; $cpu = 0; $el = 0; $execs = 0; $lr = 0
            foreach ($r in $rt) {
                $act += [double]$r.ActualRows; $execs += [double]$r.ActualExecutions; $lr += [double]$r.ActualLogicalReads
                if ($r.ActualCPUms) { $cpu += [double]$r.ActualCPUms }
                if ($r.ActualElapsedms) { $el = [Math]::Max($el, [double]$r.ActualElapsedms) }
            }
            $est = [double]$op.EstimateRows * [Math]::Max(1, [double]$op.EstimateRebinds + [double]$op.EstimateRewinds + 1)
            $ratio = if ($est -gt 0) { [Math]::Round($act / $est, 2) } else { 'n/a' }
            $extra = @()
            $obj = $op.SelectSingleNode('.//p:Object', $ns); if ($obj -and $op.PhysicalOp -match 'Scan|Seek|Lookup') { $extra += "obj=$($obj.Table)$(if ($obj.Index) { '.' + $obj.Index })" }
            $dv = $op.SelectNodes('p:ComputeScalar/p:DefinedValues/p:DefinedValue', $ns)
            foreach ($d in $dv) {
                $s = $d.SelectSingleNode('p:ScalarOperator', $ns)
                if ($s -and $s.ScalarString) {
                    $ss = $s.ScalarString; if ($ss.Length -gt 140) { $ss = $ss.Substring(0, 140) + '...' }
                    $extra += "defines " + $d.SelectSingleNode('p:ColumnReference', $ns).Column + " = " + $ss
                }
            }
            $pred = $op.SelectSingleNode('*/p:Predicate/p:ScalarOperator', $ns)
            if ($pred) { $ps = $pred.ScalarString; if ($ps.Length -gt 160) { $ps = $ps.Substring(0, 160) + "... [len=$($pred.ScalarString.Length)]" }; $extra += "predicate: $ps" }
            if ($op.SelectSingleNode('.//p:UserDefinedFunction', $ns)) { $extra += 'SCALAR-UDF-CALL' }
            $ow = $op.SelectSingleNode('p:Warnings', $ns); if ($ow) { $extra += "WARN " + ($ow.OuterXml -replace 'xmlns="[^"]*"', '') }
            Write-Output ("  [{0,2}] {1,-22} {2,-20} est={3,10} act={4,10} x{5,-6} cpu={6,6}ms el={7,6}ms reads={8} {9}" -f `
                $op.NodeId, $op.PhysicalOp, $op.LogicalOp, [Math]::Round($est, 0), $act, $ratio, $cpu, $el, $lr, ($extra -join ' | '))
        }
    }
}
