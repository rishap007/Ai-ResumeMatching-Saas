# =============================================================================
# CONTAINER VERIFICATION SCRIPT
# =============================================================================
# This PowerShell script verifies that all Docker containers are running
# and services are accessible
# =============================================================================

Write-Host "🚀 Starting Container Verification..." -ForegroundColor Green

# Function to check if a port is accessible
function Test-Port {
    param(
        [string]$Host,
        [int]$Port,
        [int]$TimeoutSeconds = 5
    )
    
    try {
        $tcp = New-Object System.Net.Sockets.TcpClient
        $tcp.ReceiveTimeout = $TimeoutSeconds * 1000
        $tcp.SendTimeout = $TimeoutSeconds * 1000
        $tcp.Connect($Host, $Port)
        $tcp.Close()
        return $true
    }
    catch {
        return $false
    }
}

# Function to check container health
function Test-ContainerHealth {
    param([string]$ContainerName)
    
    $status = docker inspect --format='{{.State.Health.Status}}' $ContainerName 2>$null
    return $status -eq "healthy"
}

# Function to wait for service
function Wait-ForService {
    param(
        [string]$ServiceName,
        [string]$Host,
        [int]$Port,
        [int]$MaxWaitSeconds = 60
    )
    
    Write-Host "⏳ Waiting for $ServiceName to be ready..." -ForegroundColor Yellow
    
    $elapsed = 0
    while ($elapsed -lt $MaxWaitSeconds) {
        if (Test-Port -Host $Host -Port $Port) {
            Write-Host "✅ $ServiceName is ready!" -ForegroundColor Green
            return $true
        }
        Start-Sleep -Seconds 2
        $elapsed += 2
        Write-Host "." -NoNewline -ForegroundColor Gray
    }
    
    Write-Host "❌ $ServiceName failed to start within $MaxWaitSeconds seconds" -ForegroundColor Red
    return $false
}

# =============================================================================
# MAIN VERIFICATION PROCESS
# =============================================================================

Write-Host "`n📋 Checking Docker Compose services..." -ForegroundColor Cyan

# Check if Docker is running
try {
    docker --version | Out-Null
    Write-Host "✅ Docker is available" -ForegroundColor Green
}
catch {
    Write-Host "❌ Docker is not available or not running" -ForegroundColor Red
    Write-Host "Please start Docker Desktop and try again." -ForegroundColor Yellow
    exit 1
}

# Check if docker-compose.yml exists
if (!(Test-Path "docker-compose.yml")) {
    Write-Host "❌ docker-compose.yml not found in current directory" -ForegroundColor Red
    Write-Host "Please run this script from the project root directory." -ForegroundColor Yellow
    exit 1
}

Write-Host "`n🐳 Checking container status..." -ForegroundColor Cyan

# List of expected containers
$containers = @(
    @{Name="jobmatch-postgres"; Port=5432; Service="PostgreSQL"},
    @{Name="jobmatch-pgadmin"; Port=5050; Service="pgAdmin"},
    @{Name="jobmatch-redis"; Port=6379; Service="Redis"},
    @{Name="jobmatch-rabbitmq"; Port=5672; Service="RabbitMQ"}
)

$allHealthy = $true

foreach ($container in $containers) {
    $containerExists = docker ps --format "table {{.Names}}" | Select-String -Pattern $container.Name -Quiet
    
    if ($containerExists) {
        Write-Host "✅ Container $($container.Name) is running" -ForegroundColor Green
        
        # Check if service is accessible
        if (Wait-ForService -ServiceName $container.Service -Host "localhost" -Port $container.Port -MaxWaitSeconds 30) {
            Write-Host "✅ $($container.Service) service is accessible on port $($container.Port)" -ForegroundColor Green
        } else {
            Write-Host "⚠️  $($container.Service) container is running but service is not accessible" -ForegroundColor Yellow
            $allHealthy = $false
        }
    } else {
        Write-Host "❌ Container $($container.Name) is not running" -ForegroundColor Red
        $allHealthy = $false
    }
}

# =============================================================================
# DATABASE CONNECTION TEST
# =============================================================================

Write-Host "`n🗄️  Testing database connection..." -ForegroundColor Cyan

try {
    # Test PostgreSQL connection
    $pgResult = docker exec jobmatch-postgres pg_isready -U jobmatch -d jobmatch_dev 2>$null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "✅ PostgreSQL database is ready" -ForegroundColor Green
        
        # Test database query
        $queryResult = docker exec jobmatch-postgres psql -U jobmatch -d jobmatch_dev -c "SELECT COUNT(*) FROM tenants;" 2>$null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "✅ Database schema is initialized" -ForegroundColor Green
        } else {
            Write-Host "⚠️  Database schema may not be fully initialized" -ForegroundColor Yellow
        }
    } else {
        Write-Host "❌ PostgreSQL database is not ready" -ForegroundColor Red
        $allHealthy = $false
    }
} catch {
    Write-Host "❌ Failed to test PostgreSQL connection" -ForegroundColor Red
    $allHealthy = $false
}

# =============================================================================
# REDIS CONNECTION TEST
# =============================================================================

Write-Host "`n📦 Testing Redis connection..." -ForegroundColor Cyan

try {
    $redisResult = docker exec jobmatch-redis redis-cli ping 2>$null
    if ($redisResult -eq "PONG") {
        Write-Host "✅ Redis is responding" -ForegroundColor Green
    } else {
        Write-Host "❌ Redis is not responding" -ForegroundColor Red
        $allHealthy = $false
    }
} catch {
    Write-Host "❌ Failed to test Redis connection" -ForegroundColor Red
    $allHealthy = $false
}

# =============================================================================
# RABBITMQ CONNECTION TEST
# =============================================================================

Write-Host "`n🐰 Testing RabbitMQ connection..." -ForegroundColor Cyan

try {
    $rabbitmqResult = docker exec jobmatch-rabbitmq rabbitmqctl status 2>$null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "✅ RabbitMQ is running" -ForegroundColor Green
        
        # Check queues
        $queuesResult = docker exec jobmatch-rabbitmq rabbitmqctl list_queues -p jobmatch name messages 2>$null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "✅ RabbitMQ queues are configured" -ForegroundColor Green
        } else {
            Write-Host "⚠️  RabbitMQ queues may not be configured" -ForegroundColor Yellow
        }
    } else {
        Write-Host "❌ RabbitMQ is not running properly" -ForegroundColor Red
        $allHealthy = $false
    }
} catch {
    Write-Host "❌ Failed to test RabbitMQ connection" -ForegroundColor Red
    $allHealthy = $false
}

# =============================================================================
# SUMMARY AND RECOMMENDATIONS
# =============================================================================

Write-Host "`n📊 Verification Summary" -ForegroundColor Cyan
Write-Host "===========================================" -ForegroundColor Gray

if ($allHealthy) {
    Write-Host "🎉 All services are running and accessible!" -ForegroundColor Green
    Write-Host "`n🌐 Service URLs:" -ForegroundColor Cyan
    Write-Host "   • pgAdmin: http://localhost:5050 (admin@jobmatch.dev / admin123)" -ForegroundColor White
    Write-Host "   • RabbitMQ Management: http://localhost:15672 (jobmatch / jobmatch123)" -ForegroundColor White
    Write-Host "   • PostgreSQL: localhost:5432 (jobmatch / jobmatch123)" -ForegroundColor White
    Write-Host "   • Redis: localhost:6379" -ForegroundColor White
    
    Write-Host "`n✨ Ready for development!" -ForegroundColor Green
    Write-Host "You can now proceed to Phase 2: Backend Development" -ForegroundColor Yellow
} else {
    Write-Host "⚠️  Some services are not running properly." -ForegroundColor Yellow
    Write-Host "`n🛠️  Troubleshooting steps:" -ForegroundColor Cyan
    Write-Host "   1. Check Docker Desktop is running" -ForegroundColor White
    Write-Host "   2. Run: docker-compose down && docker-compose up -d" -ForegroundColor White
    Write-Host "   3. Check container logs: docker-compose logs <service-name>" -ForegroundColor White
    Write-Host "   4. Verify .env file configuration" -ForegroundColor White
}

Write-Host "`n🔍 For detailed logs, run:" -ForegroundColor Cyan
Write-Host "   docker-compose logs -f" -ForegroundColor Gray

# =============================================================================
# CONTAINER RESOURCE USAGE
# =============================================================================

Write-Host "`n💻 Container Resource Usage:" -ForegroundColor Cyan
try {
    docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}"
} catch {
    Write-Host "Unable to fetch container stats" -ForegroundColor Yellow
}

Write-Host "`n✅ Verification completed!" -ForegroundColor Green