param(
    [string]$Action = "all"
)

$AWS_REGION = "us-east-1"
$LAMBDA_FN = "opensearch-marketplace-indexer"
aws configure set default.region $AWS_REGION

function Invoke-Lambda {
    param([string]$Payload)
    $payloadFile = "$env:TEMP\opensearch_payload.json"
    $respFile = "$env:TEMP\opensearch_response.json"
    $Payload | Out-File -FilePath $payloadFile -Encoding ascii
    & "C:\Program Files\Amazon\AWSCLIV2\aws.exe" lambda invoke --function-name $LAMBDA_FN --region $AWS_REGION --cli-binary-format raw-in-base64-out --payload fileb://$payloadFile $respFile | Out-Null
    $result = Get-Content $respFile -Raw | ConvertFrom-Json
    return $result
}

function Step1-Index {
    Write-Host "=== Step 1: Indexing sample marketplace data ===" -ForegroundColor Cyan
    $resp = Invoke-Lambda -Payload '{"action":"index"}'
    Write-Host "Status: $($resp.statusCode)" -ForegroundColor Green
    $body = $resp.body | ConvertFrom-Json
    Write-Host "Indexed $($body.total_documents) documents into '$($body.index)'" -ForegroundColor Green
    $body.indexed | ForEach-Object { Write-Host "  - $($_.title) [$($_.result)]" }
    return $body
}

function Step2-Search {
    Write-Host "`n=== Step 2: Search Queries ===" -ForegroundColor Cyan
    
    Write-Host "`n[Search] All marketplace items:" -ForegroundColor Yellow
    $resp = Invoke-Lambda -Payload '{"action":"search","query":{}}'
    if ($resp.statusCode -eq 200) {
        $body = $resp.body | ConvertFrom-Json
        Write-Host "  Found $($body.total_hits) items" -ForegroundColor Green
        $body.results | ForEach-Object { Write-Host "  - $($_.source.title) (`$$($_.source.price), vendor: $($_.source.vendor))" }
    }

    Write-Host "`n[Search] Security category:" -ForegroundColor Yellow
    $resp = Invoke-Lambda -Payload '{"action":"search","query":{"category":"Security"}}'
    if ($resp.statusCode -eq 200) {
        $body = $resp.body | ConvertFrom-Json
        Write-Host "  Found $($body.total_hits) items" -ForegroundColor Green
        $body.results | ForEach-Object { Write-Host "  - $($_.source.title) (rating: $($_.source.rating))" }
    }

    Write-Host "`n[Search] Title contains 'Cloud':" -ForegroundColor Yellow
    $resp = Invoke-Lambda -Payload '{"action":"search","query":{"title":"Cloud"}}'
    if ($resp.statusCode -eq 200) {
        $body = $resp.body | ConvertFrom-Json
        Write-Host "  Found $($body.total_hits) items" -ForegroundColor Green
        $body.results | ForEach-Object { Write-Host "  - $($_.source.title) (price: `$$($_.source.price))" }
    }
}

function Step3-CloudWatch {
    Write-Host "`n=== Step 3: CloudWatch Dashboard & Alarms ===" -ForegroundColor Cyan
    
    Write-Host "Dashboard URL:" -ForegroundColor Yellow
    $dashboard = & "C:\Program Files\Amazon\AWSCLIV2\aws.exe" cloudwatch get-dashboard --dashboard-name DevOps-Task1-Marketplace --region $AWS_REGION --query 'DashboardName' --output text
    Write-Host "  Dashboard: $dashboard" -ForegroundColor Green
    Write-Host "  Open in browser: https://console.aws.amazon.com/cloudwatch/home?region=$AWS_REGION#dashboards:name=DevOps-Task1-Marketplace" -ForegroundColor Green

    Write-Host "`nAlarms:" -ForegroundColor Yellow
    $alarms = & "C:\Program Files\Amazon\AWSCLIV2\aws.exe" cloudwatch describe-alarms --region $AWS_REGION --alarm-name-prefix opensearch --query 'MetricAlarms[*].[AlarmName,StateValue]' --output table
    Write-Host $alarms
}

function Step4-CloudTrail {
    Write-Host "`n=== Step 4: CloudTrail Audit Logs ===" -ForegroundColor Cyan
    $trails = & "C:\Program Files\Amazon\AWSCLIV2\aws.exe" cloudtrail describe-trails --region $AWS_REGION --query 'trailList[*].[Name,IsLogging]' --output table
    Write-Host $trails

    Write-Host "`nRecent audit events (last 10):" -ForegroundColor Yellow
    $events = & "C:\Program Files\Amazon\AWSCLIV2\aws.exe" cloudtrail lookup-events --region $AWS_REGION --max-results 10 --query 'Events[*].[EventTime,EventName,Username]' --output table 2>&1
    Write-Host $events
}

function Step5-LoadTest {
    Write-Host "`n=== Step 5: Load Test (sends 50 search requests) ===" -ForegroundColor Cyan
    $queries = @(
        '{"action":"search","query":{"category":"Security"}}',
        '{"action":"search","query":{"title":"Cloud"}}',
        '{"action":"search","query":{"category":"Data"}}',
        '{"action":"search","query":{"vendor":"CodeFlow Inc"}}',
        '{"action":"search","query":{"category":"Productivity"}}'
    )

    $i = 0
    $success = 0
    $failed = 0
    $maxRequests = 50
    
    while ($i -lt $maxRequests) {
        $query = $queries[$i % $queries.Length]
        try {
            $resp = Invoke-Lambda -Payload $query
            if ($resp.statusCode -eq 200) { $success++ } else { $failed++ }
        } catch {
            $failed++
        }
        $i++
        if ($i % 10 -eq 0 -or $i -eq $maxRequests) {
            Write-Host "  Progress: $i/$maxRequests requests (success: $success, failed: $failed)" -ForegroundColor Yellow
        }
    }
    Write-Host "Load test complete: $success successful, $failed failed" -ForegroundColor Green
}

switch ($Action) {
    "index" { Step1-Index }
    "search" { Step2-Search }
    "cw" { Step3-CloudWatch }
    "ct" { Step4-CloudTrail }
    "load" { Step5-LoadTest }
    "all" {
        Step1-Index
        Step2-Search
        Step3-CloudWatch
        Step4-CloudTrail
        Write-Host "`n=== Demo Complete ===" -ForegroundColor Cyan
        Write-Host "OpenSearch Dashboard: https://vpc-marketplace-search-v2-sugk2fak65dnw3nr7vxy2zfa6q.us-east-1.es.amazonaws.com/_dashboards/" -ForegroundColor Green
    }
    default {
        Write-Host "Usage: .\demo.ps1 [-Action index|search|cw|ct|load|all]" -ForegroundColor Yellow
    }
}
