// Test connectivity to internal servers
const { getConfig } = require('./config/env');
const net = require('net');
const dns = require('dns').promises;

// Colors for console output
const colors = {
  reset: '\x1b[0m',
  green: '\x1b[32m',
  red: '\x1b[31m',
  yellow: '\x1b[33m',
  cyan: '\x1b[36m'
};

/**
 * Test TCP connection to a host:port
 */
async function testTCPConnection(host, port, serviceName) {
  return new Promise((resolve) => {
    const client = new net.Socket();
    const timeout = 5000;
    
    let isResolved = false;
    
    const timer = setTimeout(() => {
      if (!isResolved) {
        isResolved = true;
        client.destroy();
        resolve({
          service: serviceName,
          host,
          port,
          status: 'timeout',
          message: `Connection timeout after ${timeout}ms`
        });
      }
    }, timeout);
    
    client.connect(port, host, () => {
      if (!isResolved) {
        isResolved = true;
        clearTimeout(timer);
        client.end();
        resolve({
          service: serviceName,
          host,
          port,
          status: 'success',
          message: 'Connected successfully'
        });
      }
    });
    
    client.on('error', (err) => {
      if (!isResolved) {
        isResolved = true;
        clearTimeout(timer);
        client.destroy();
        resolve({
          service: serviceName,
          host,
          port,
          status: 'error',
          message: err.message
        });
      }
    });
  });
}

/**
 * Test DNS resolution
 */
async function testDNS(hostname) {
  try {
    const addresses = await dns.resolve4(hostname);
    return {
      hostname,
      status: 'success',
      addresses,
      message: `Resolved to: ${addresses.join(', ')}`
    };
  } catch (err) {
    return {
      hostname,
      status: 'error',
      message: err.message
    };
  }
}

/**
 * Test database file
 */
function testDatabase() {
  const fs = require('fs');
  const dbPath = getConfig().databasePath;
  
  try {
    if (fs.existsSync(dbPath)) {
      const stats = fs.statSync(dbPath);
      return {
        service: 'Database',
        path: dbPath,
        status: 'success',
        message: `File exists (${(stats.size / 1024).toFixed(2)} KB)`
      };
    } else {
      return {
        service: 'Database',
        path: dbPath,
        status: 'error',
        message: 'Database file not found'
      };
    }
  } catch (err) {
    return {
      service: 'Database',
      path: dbPath,
      status: 'error',
      message: err.message
    };
  }
}

/**
 * Print result with colors
 */
function printResult(result) {
  const statusColor = result.status === 'success' ? colors.green : 
                     result.status === 'timeout' ? colors.yellow : colors.red;
  const statusIcon = result.status === 'success' ? '✅' : 
                    result.status === 'timeout' ? '⏱️' : '❌';
  
  console.log(`${statusIcon} ${colors.cyan}${result.service || result.hostname}${colors.reset}`);
  if (result.host) {
    console.log(`   Host: ${result.host}:${result.port}`);
  }
  if (result.path) {
    console.log(`   Path: ${result.path}`);
  }
  console.log(`   ${statusColor}${result.message}${colors.reset}\n`);
}

/**
 * Main test function
 */
async function runConnectivityTests() {
  console.log('\n========================================');
  console.log('🔍 CONNECTIVITY TEST');
  console.log('========================================\n');
  
  // Get configuration
  const config = getConfig();
  const smtpHost = config.smtp.host || 'localhost';
  const smtpPort = config.smtp.port;
  const companyDomain = config.companyDomain || 'example.com';
  
  console.log(`${colors.cyan}Configuration:${colors.reset}`);
  console.log(`  SMTP Host: ${smtpHost}`);
  console.log(`  SMTP Port: ${smtpPort}`);
  console.log(`  Company Domain: ${companyDomain}\n`);
  
  console.log('========================================');
  console.log('Testing Services...\n');
  console.log('========================================\n');
  
  // Test 1: Exchange Server SMTP
  console.log('1️⃣  Exchange Server (SMTP)');
  const smtpResult = await testTCPConnection(smtpHost, smtpPort, 'Exchange SMTP');
  printResult(smtpResult);
  
  // Test 2: DNS Resolution
  console.log('2️⃣  DNS Resolution');
  const dnsResult = await testDNS(companyDomain);
  printResult(dnsResult);
  
  // Test 3: Database
  console.log('3️⃣  SQLite Database');
  const dbResult = testDatabase();
  printResult(dbResult);
  
  // Test 4: Check if server is running on port 3000
  console.log('4️⃣  Backend Server (Port 3000)');
  const serverResult = await testTCPConnection('localhost', 3000, 'Backend Server');
  printResult(serverResult);
  
  // Summary
  console.log('========================================');
  console.log('📊 SUMMARY');
  console.log('========================================\n');
  
  const results = [smtpResult, dnsResult, dbResult, serverResult];
  const successCount = results.filter(r => r.status === 'success').length;
  const totalCount = results.length;
  
  if (successCount === totalCount) {
    console.log(`${colors.green}✅ All services connected (${successCount}/${totalCount})${colors.reset}`);
  } else {
    console.log(`${colors.yellow}⚠️  ${successCount}/${totalCount} services connected${colors.reset}`);
  }
  
  console.log('\n========================================\n');
  
  // Exit with error code if any test failed
  process.exit(successCount === totalCount ? 0 : 1);
}

// Run tests
runConnectivityTests().catch(err => {
  console.error('Test error:', err);
  process.exit(1);
});
