# Chạy các bước lab có trace, theo từng phase. Chạy từ thư mục gốc repo:
#   powershell -ExecutionPolicy Bypass -File scratch\run_evidence.ps1 -Phase 1
# Cần .env có LANGFUSE_* (và GOOGLE_API_KEY cho CP1). Giữa các phase có bước mở PR trên GitHub.
param([Parameter(Mandatory = $true)][ValidateSet("cp1", "1", "2", "3", "4")][string]$Phase,
      [ValidateSet("", "pr", "incident")][string]$Step = "")

$ErrorActionPreference = "Stop"
$env:PYTHONIOENCODING = "utf-8"
$Py = ".\.venv\Scripts\python.exe"
$Ev = "submission\evidence"
$Repo = "https://github.com/fishiousrend05/K5-Track2-DAY26-NguyenDucTrong-2A202603644-LLMOps-AgentOps-Release-Observability"

function Invoke-Lab([string]$Log, [string[]]$LabArgs) {
    Write-Host "`n>>> python src/run.py $($LabArgs -join ' ')" -ForegroundColor Cyan
    $out = & $Py src/run.py @LabArgs 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    $out | ForEach-Object { Write-Host $_ }
    if ($Log) {
        @("> python src/run.py $($LabArgs -join ' ')") + $out + @("exit=$code", "") |
            Out-File -FilePath "$Ev\$Log" -Encoding utf8 -Append
    }
    return $code
}

if (-not (Test-Path .env)) { throw "Chưa có .env — copy từ .env.example và điền key Langfuse." }

switch ($Phase) {
    "cp1" {
        & $Py src/part1_adk_tracing.py 2>&1 | Tee-Object -Variable o | Out-Null
        $o | ForEach-Object { "$_" } | Out-File "$Ev\cp1-run.log" -Encoding utf8
        $o | ForEach-Object { Write-Host "$_" }
        Write-Host "`nChụp 4 trace trên Langfuse vào $Ev (cp1-example1..4.png)." -ForegroundColor Yellow
    }
    "1" {
        # CP2 + CP3 trên main
        if ((git branch --show-current) -ne "main") { throw "Phase 1 chạy trên main" }
        Invoke-Lab "" @("init") | Out-Null
        Invoke-Lab "cp2-baseline.log" @("eval", "--label", "production") | Out-Null
        Invoke-Lab "cp2-baseline.log" @("status") | Out-Null
        Invoke-Lab "" @("eval", "--bundle", "release/bundles/v1.yaml", "--limit", "10",
            "--out", "submission/reports/eval-v1-limit10.json") | Out-Null
        $base = (Get-ChildItem submission/reports/eval-v1-417e8368.json).FullName
        Invoke-Lab "cp3-gate-inconclusive.log" @("gate", "--baseline", $base,
            "--candidate", "submission/reports/eval-v1-limit10.json") | Out-Null
        Invoke-Lab "" @("eval", "--bundle", "scratch/v1-temp.yaml") | Out-Null
        $temp = (Get-ChildItem submission/reports/eval-v1-temp-*.json).FullName
        Invoke-Lab "cp3-gate-temp.log" @("gate", "--baseline", $base, "--candidate", $temp) | Out-Null
        git add student.yaml src tests scratch release/registry.json submission report
        git commit -m "CP0-CP3: digest, gate, release, bonus; baseline v1 + gate evidence" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
        git push origin main
        Write-Host "`nLọc trace theo version v1-417e8368 trên Langfuse, chụp ảnh; chọn 2 trace priority sai." -ForegroundColor Yellow
        Write-Host "Tiếp: Phase 2." -ForegroundColor Yellow
    }
    "2" {
        # CP4: PR thêm v2.yaml
        git switch -c cp4-v2
        Invoke-Lab "cp4-ci.log" @("ci", "--candidate", "release/bundles/v2.yaml") | Out-Null
        git add release/bundles/v2.yaml
        git commit -m "CP4: candidate v2 — luật priority/escalate + ví dụ" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
        git push -u origin cp4-v2
        Write-Host "`nMở PR: $Repo/compare/main...cp4-v2  -> đợi check eval-gate XANH -> chụp ảnh (cp4-pr-green.png)." -ForegroundColor Yellow
        Write-Host "CHƯA merge. Sau đó chạy Phase 3." -ForegroundColor Yellow
    }
    "3" {
        # CP4: paused rồi promoted, trên nhánh cp4-v2
        if ((git branch --show-current) -ne "cp4-v2") { throw "Phase 3 chạy trên nhánh cp4-v2" }
        Invoke-Lab "cp4-release.log" @("release", "--candidate", "release/bundles/v2.yaml", "--judge-timeout", "0.3") | Out-Null
        Invoke-Lab "cp4-release.log" @("release", "--candidate", "release/bundles/v2.yaml") | Out-Null
        Invoke-Lab "cp4-release.log" @("status") | Out-Null
        git add release/registry.json release/audit_log.jsonl submission
        git commit -m "CP4: release v2 (paused -> promoted)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
        git push
        Write-Host "`nMerge PR cp4-v2 trên GitHub, rồi: git switch main; git pull  -> chạy Phase 4." -ForegroundColor Yellow
        Write-Host "Chụp so sánh trace v1 vs v2 trên cùng một ticket (cp4-trace-compare.png)." -ForegroundColor Yellow
    }
    "4" {
        # CP5 + bonus trên main (đã merge v2)
        if ((git branch --show-current) -ne "main") { throw "Phase 4 chạy trên main (sau khi merge cp4-v2 và git pull)" }
        $step = if ($Step) { $Step } else { Read-Host "Gõ 'pr' để tạo hotfix + nhánh PR, hoặc 'incident' sau khi đã chụp PR đỏ" }
        if ($step -eq "pr") {
            Invoke-Lab "cp5-incident.log" @("make-fault") | Out-Null
            Invoke-Lab "cp5-incident.log" @("diff", "--a", "release/bundles/v2.yaml", "--b", "release/bundles/v3-hotfix.yaml") | Out-Null
            git switch -c cp5-hotfix
            git add release/bundles/v3-hotfix.yaml
            git commit -m "hotfix: Câu trả lời tự nhiên, bớt máy móc cho đội CSKH" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
            git push -u origin cp5-hotfix
            git switch main
            git checkout cp5-hotfix -- release/bundles/v3-hotfix.yaml
            git reset -q release/bundles/v3-hotfix.yaml
            Write-Host "`nMở PR: $Repo/compare/main...cp5-hotfix -> đợi check ĐỎ -> chụp (cp5-pr-red.png). KHÔNG merge." -ForegroundColor Yellow
            Write-Host "Sau đó chạy lại Phase 4 và gõ 'incident'." -ForegroundColor Yellow
        }
        elseif ($step -eq "incident") {
            $ticket = "INC-2603"
            Invoke-Lab "cp5-incident.log" @("release", "--candidate", "release/bundles/v3-hotfix.yaml") | Out-Null
            Invoke-Lab "cp5-incident.log" @("release", "--candidate", "release/bundles/v3-hotfix.yaml",
                "--override", "emergency-promotion-v1",
                "--reason", "Sales yeu cau len trong toi nay, chap nhan rui ro va theo doi production",
                "--ticket", $ticket) | Out-Null
            Invoke-Lab "cp5-incident.log" @("eval", "--label", "production") | Out-Null
            $t0 = Get-Date
            Invoke-Lab "cp5-incident.log" @("rollback", "--to-version", "2",
                "--reason", "Regression score 88.3% -> 71.7% do temperature 1.0 trong hotfix", "--ticket", $ticket) | Out-Null
            "rollback mất $([int]((Get-Date) - $t0).TotalMilliseconds) ms" | Out-File "$Ev\cp5-incident.log" -Encoding utf8 -Append
            Invoke-Lab "cp5-incident.log" @("status") | Out-Null
            Invoke-Lab "b2-drift.log" @("drift") | Out-Null
            Invoke-Lab "b2-drift.log" @("eval", "--label", "production", "--dataset", "peak") | Out-Null
            git add release submission report scratch
            git commit -m "CP5 + B2: blocked, override-promoted, rollback to v2; drift" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
            git push origin main
            Write-Host "`nLọc trace theo version cand-6531d40c, chụp >= 2 trace lỗi (T014, T050...). Điền trace id/release id vào báo cáo." -ForegroundColor Yellow
        }
    }
}
