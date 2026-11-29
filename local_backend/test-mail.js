// Test mail service configuration
const { getConfig } = require('./config/env');

console.log('\n=== Testing Nodemailer Import ===\n');
const nodemailer = require('nodemailer');
console.log('Nodemailer:', typeof nodemailer);
console.log('createTransporter:', typeof nodemailer.createTransport);

const mailService = require('./services/mail');

async function testMail() {
  const { smtp } = getConfig();
  const recipient = process.env.TEST_EMAIL_TO || 'test@example.com';

  console.log('\n=== Testing Mail Configuration ===\n');
  
  console.log('SMTP Settings:');
  console.log('  Host:', smtp.host || '(not set)');
  console.log('  Port:', smtp.port);
  console.log('  From:', smtp.fromEmail);
  console.log('  Name:', smtp.fromName);
  
  console.log('\n--- Sending test email ---\n');
  
  try {
    const result = await mailService.sendEmail({
      to: recipient,
      subject: 'Test Email from Meeting Scheduler',
      html: '<h1>Test Email</h1><p>This is a test email from the meeting scheduler system.</p>',
      text: 'This is a test email from the meeting scheduler system.'
    });
    
    console.log('\n✅ Email sent successfully!');
    console.log('Result:', result);
  } catch (error) {
    console.error('\n❌ Email sending failed:');
    console.error('Error:', error.message);
    console.error('Stack:', error.stack);
    process.exit(1);
  }
  
  process.exit(0);
}

testMail();
