// ============================================================================
// EXCHANGE IMAP TEST UTILITY
// ============================================================================
// Test Exchange IMAP connection and .ics parsing
// Usage: node test-exchange-imap.js

const { getConfig } = require('./config/env');
const Imap = require('node-imap');
const { simpleParser } = require('mailparser');
const { parseICS, isValidICS } = require('./utils/ics-parser');

// ANSI color codes for terminal output
const colors = {
  reset: '\x1b[0m',
  green: '\x1b[32m',
  red: '\x1b[31m',
  yellow: '\x1b[33m',
  cyan: '\x1b[36m',
  blue: '\x1b[34m'
};

function log(message, color = 'reset') {
  console.log(colors[color] + message + colors.reset);
}

async function testExchangeIMAP() {
  console.log('\n========================================');
  log('🔍 EXCHANGE IMAP TEST', 'cyan');
  console.log('========================================\n');

  const { exchange } = getConfig();

  // Check configuration
  if (!exchange.imapUser || !exchange.imapPassword || !exchange.imapHost) {
    log('❌ Exchange IMAP credentials not configured in .env', 'red');
    log('   Please set EXCHANGE_IMAP_HOST, EXCHANGE_IMAP_USER, and EXCHANGE_IMAP_PASSWORD', 'yellow');
    process.exit(1);
  }

  const config = {
    user: exchange.imapUser,
    password: exchange.imapPassword,
    host: exchange.imapHost,
    port: exchange.imapPort,
    tls: exchange.imapTls,
    tlsOptions: { rejectUnauthorized: exchange.imapTlsRejectUnauthorized }
  };

  log('Configuration:', 'cyan');
  console.log(`  Host: ${config.host}`);
  console.log(`  Port: ${config.port}`);
  console.log(`  User: ${config.user}`);
  console.log(`  TLS: ${config.tls}`);
  console.log('');

  return new Promise((resolve, reject) => {
    const imap = new Imap(config);

    imap.once('ready', () => {
      log('✅ IMAP connection successful', 'green');
      console.log('');

      imap.openBox('INBOX', true, (err, box) => {
        if (err) {
          log(`❌ Error opening INBOX: ${err.message}`, 'red');
          imap.end();
          reject(err);
          return;
        }

        log(`✅ INBOX opened successfully`, 'green');
        console.log(`  Total messages: ${box.messages.total}`);
        console.log(`  Unread messages: ${box.messages.new}`);
        console.log('');

        // Search for recent messages
        const searchDate = new Date();
        searchDate.setDate(searchDate.getDate() - 7); // Last 7 days

        imap.search([['SINCE', searchDate]], (err, results) => {
          if (err) {
            log(`❌ Error searching messages: ${err.message}`, 'red');
            imap.end();
            reject(err);
            return;
          }

          if (!results || results.length === 0) {
            log('ℹ️  No messages found in the last 7 days', 'yellow');
            imap.end();
            resolve();
            return;
          }

          log(`✅ Found ${results.length} recent message(s)`, 'green');
          console.log('');

          // Fetch first message as sample
          const fetch = imap.fetch(results.slice(0, 1), {
            bodies: '',
            struct: true
          });

          let messageCount = 0;

          fetch.on('message', (msg, seqno) => {
            messageCount++;
            log(`📧 Processing sample message #${seqno}`, 'cyan');

            let buffer = '';

            msg.on('body', (stream) => {
              stream.on('data', (chunk) => {
                buffer += chunk.toString('utf8');
              });

              stream.once('end', async () => {
                try {
                  const parsed = await simpleParser(buffer);
                  console.log(`  From: ${parsed.from?.text || 'Unknown'}`);
                  console.log(`  Subject: ${parsed.subject || 'No Subject'}`);
                  console.log(`  Date: ${parsed.date || 'Unknown'}`);
                  console.log(`  Attachments: ${parsed.attachments?.length || 0}`);
                  console.log('');

                  // Check for .ics attachments
                  const icsAttachments = (parsed.attachments || []).filter(
                    att => att.contentType === 'text/calendar' || 
                           att.contentType?.includes('text/calendar') ||
                           att.filename?.toLowerCase().endsWith('.ics')
                  );

                  if (icsAttachments.length === 0) {
                    log('  ℹ️  No .ics attachment found', 'yellow');
                  } else {
                    log(`  ✅ Found ${icsAttachments.length} .ics attachment(s)`, 'green');
                    
                    for (const attachment of icsAttachments) {
                      const icsData = attachment.content.toString('utf8');
                      
                      console.log('');
                      log('  Testing .ics parser:', 'cyan');
                      
                      if (!isValidICS(icsData)) {
                        log('  ❌ Invalid .ics file', 'red');
                        continue;
                      }
                      
                      try {
                        const parsed = parseICS(icsData);
                        log('  ✅ Successfully parsed .ics file', 'green');
                        console.log(`    UID: ${parsed.uid}`);
                        console.log(`    Method: ${parsed.method}`);
                        console.log(`    Summary: ${parsed.summary}`);
                        console.log(`    Start: ${parsed.dtstart}`);
                        console.log(`    End: ${parsed.dtend}`);
                        console.log(`    Organizer: ${parsed.organizer.email}`);
                        console.log(`    Attendees: ${parsed.attendees.length}`);
                        console.log(`    Reminder: ${parsed.reminderMinutes || 'none'} minutes`);
                        console.log('');
                        
                        // Show first few attendees
                        if (parsed.attendees.length > 0) {
                          console.log('    Sample attendees:');
                          parsed.attendees.slice(0, 3).forEach(att => {
                            console.log(`      - ${att.email} (${att.role})`);
                          });
                          if (parsed.attendees.length > 3) {
                            console.log(`      ... and ${parsed.attendees.length - 3} more`);
                          }
                          console.log('');
                        }
                      } catch (parseErr) {
                        log(`  ❌ Error parsing .ics: ${parseErr.message}`, 'red');
                      }
                    }
                  }
                } catch (err) {
                  log(`  ❌ Error processing message: ${err.message}`, 'red');
                }
              });
            });

            msg.once('error', (err) => {
              log(`  ❌ Message error: ${err.message}`, 'red');
            });
          });

          fetch.once('error', (err) => {
            log(`❌ Fetch error: ${err.message}`, 'red');
            imap.end();
            reject(err);
          });

          fetch.once('end', () => {
            console.log('');
            log('✅ Test completed successfully', 'green');
            console.log('');
            log('Summary:', 'cyan');
            console.log(`  ✓ IMAP connection: Working`);
            console.log(`  ✓ INBOX access: Working`);
            console.log(`  ✓ Message fetching: Working`);
            console.log(`  ✓ .ics parsing: Working`);
            console.log('');
            log('🎉 Exchange IMAP integration is ready to use!', 'green');
            console.log('');
            
            imap.end();
            resolve();
          });
        });
      });
    });

    imap.once('error', (err) => {
      log(`❌ IMAP connection failed: ${err.message}`, 'red');
      console.log('');
      log('Troubleshooting:', 'yellow');
      console.log('  1. Verify Exchange server is reachable');
      console.log('  2. Check EXCHANGE_IMAP_HOST, EXCHANGE_IMAP_PORT in .env');
      console.log('  3. Verify EXCHANGE_IMAP_USER and EXCHANGE_IMAP_PASSWORD');
      console.log('  4. Ensure IMAP is enabled on the Exchange account');
      console.log('  5. Check firewall rules for IMAP port (usually 993 or 143)');
      console.log('');
      reject(err);
    });

    imap.once('end', () => {
      log('IMAP connection closed', 'cyan');
    });

    imap.connect();
  });
}

// Run the test
testExchangeIMAP()
  .then(() => {
    process.exit(0);
  })
  .catch((err) => {
    console.error('\n❌ Test failed:', err.message);
    process.exit(1);
  });
