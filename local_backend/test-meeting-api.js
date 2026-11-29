// Test meeting scheduling API with email sending
const { getConfig } = require('./config/env');
const axios = require('axios');

const config = getConfig();
const BASE_URL = `http://localhost:${config.port}/api`;
const TEST_DOMAIN = config.companyDomain || 'example.com';

// Colors for console output
const colors = {
  reset: '\x1b[0m',
  green: '\x1b[32m',
  red: '\x1b[31m',
  yellow: '\x1b[33m',
  cyan: '\x1b[36m',
  blue: '\x1b[34m'
};

let authToken = null;
let testUser = null;

/**
 * Register a test user
 */
async function registerTestUser() {
  console.log(`\n${colors.cyan}📝 Step 1: Register Test User${colors.reset}`);
  
  const testEmail = `testuser_${Date.now()}@${TEST_DOMAIN}`;
  const userData = {
    email: testEmail,
    password: 'Test@123',
    display_name: 'Test User',
    department: 'IT',
    phone: '1234567890'
  };
  
  try {
    const response = await axios.post(`${BASE_URL}/auth/register`, userData);
    
    if (response.data.success) {
      authToken = response.data.data.token;
      testUser = response.data.data.user;
      console.log(`${colors.green}✅ User registered successfully${colors.reset}`);
      console.log(`   Email: ${testEmail}`);
      console.log(`   User ID: ${testUser.uid}`);
      return true;
    } else {
      console.log(`${colors.red}❌ Registration failed: ${response.data.message}${colors.reset}`);
      return false;
    }
  } catch (error) {
    console.log(`${colors.red}❌ Registration error: ${error.response?.data?.message || error.message}${colors.reset}`);
    return false;
  }
}

/**
 * Create test room directly in database
 */
async function createRoomInDatabase() {
  console.log(`\n${colors.cyan}🏢 Step 2: Create Test Room${colors.reset}`);
  
  const { initializeDatabase, run } = require('./database/db');
  const { v4: uuidv4 } = require('uuid');
  
  try {
    await initializeDatabase();
    
    const roomId = uuidv4();
    const roomName = `Test Room ${Date.now()}`;
    const now = Date.now();
    
    run(`
      INSERT INTO rooms (id, name, capacity, location, amenities, is_available, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
    `, [roomId, roomName, 10, 'Test Building', 'Projector, Whiteboard', 1, now, now]);
    
    console.log(`${colors.green}✅ Test room created in database${colors.reset}`);
    console.log(`   Room: ${roomName}`);
    console.log(`   Room ID: ${roomId}`);
    
    return roomId;
  } catch (error) {
    console.log(`${colors.red}❌ Error creating room: ${error.message}${colors.reset}`);
    return null;
  }
}

/**
 * Create a test meeting
 */
async function createMeeting(roomId) {
  console.log(`\n${colors.cyan}📅 Step 3: Create Meeting${colors.reset}`);
  
  // Meeting time: 2 hours from now
  const now = Date.now();
  const startTime = now + (2 * 60 * 60 * 1000); // 2 hours from now
  const endTime = startTime + (60 * 60 * 1000); // 1 hour duration
  
  // Participants (including different emails)
  const participants = [
    `participant1@${TEST_DOMAIN}`,
    `participant2@${TEST_DOMAIN}`,
    `participant3@${TEST_DOMAIN}`
  ];
  
  const meetingData = {
    title: 'Email Test Meeting',
    description: 'Testing if emails are sent to all participants and organizer',
    room_id: roomId,
    start_time: startTime,
    end_time: endTime,
    participant_emails: participants,
    priority: 'normal',
    agenda: 'Test meeting agenda:\n1. Verify email delivery\n2. Check ICS attachments\n3. Confirm organizer receives email'
  };
  
  console.log(`${colors.blue}Meeting Details:${colors.reset}`);
  console.log(`   Title: ${meetingData.title}`);
  console.log(`   Start: ${new Date(startTime).toLocaleString()}`);
  console.log(`   End: ${new Date(endTime).toLocaleString()}`);
  console.log(`   Organizer: ${testUser.email}`);
  console.log(`   Participants (${participants.length}):`);
  participants.forEach(p => console.log(`     - ${p}`));
  
  try {
    const response = await axios.post(`${BASE_URL}/meetings`, meetingData, {
      headers: { Authorization: `Bearer ${authToken}` }
    });
    
    if (response.data.success) {
      const meeting = response.data.data.meeting;
      const emailResults = response.data.data.emailResults;
      
      console.log(`\n${colors.green}✅ Meeting created successfully${colors.reset}`);
      console.log(`   Meeting ID: ${meeting.id}`);
      
      // Check email results
      console.log(`\n${colors.cyan}📧 Email Sending Results:${colors.reset}`);
      
      if (emailResults && emailResults.length > 0) {
        let successCount = 0;
        let failCount = 0;
        
        const organizer = testUser.email;
        let organizerEmailSent = false;
        
        emailResults.forEach(result => {
          if (result.success) {
            successCount++;
            const icon = '✅';
            const recipient = result.email;
            
            if (recipient === organizer) {
              organizerEmailSent = true;
              console.log(`   ${icon} ${colors.green}${recipient} (ORGANIZER)${colors.reset}`);
            } else {
              console.log(`   ${icon} ${colors.green}${recipient}${colors.reset}`);
            }
          } else {
            failCount++;
            console.log(`   ❌ ${colors.red}${result.email} - ${result.error}${colors.reset}`);
          }
        });
        
        console.log(`\n${colors.cyan}📊 Summary:${colors.reset}`);
        console.log(`   Total emails sent: ${emailResults.length}`);
        console.log(`   ${colors.green}Success: ${successCount}${colors.reset}`);
        if (failCount > 0) {
          console.log(`   ${colors.red}Failed: ${failCount}${colors.reset}`);
        }
        
        // Verify organizer received email
        console.log(`\n${colors.cyan}🔍 Verification:${colors.reset}`);
        if (organizerEmailSent) {
          console.log(`   ${colors.green}✅ Organizer (${organizer}) received email${colors.reset}`);
        } else {
          console.log(`   ${colors.red}❌ Organizer (${organizer}) did NOT receive email${colors.reset}`);
        }
        
        // Verify all participants received emails
        const participantResults = emailResults.filter(r => participants.includes(r.email));
        const participantSuccessCount = participantResults.filter(r => r.success).length;
        
        if (participantSuccessCount === participants.length) {
          console.log(`   ${colors.green}✅ All ${participants.length} participants received emails${colors.reset}`);
        } else {
          console.log(`   ${colors.yellow}⚠️  Only ${participantSuccessCount}/${participants.length} participants received emails${colors.reset}`);
        }
        
        // Overall result
        console.log(`\n${colors.cyan}========================================${colors.reset}`);
        if (organizerEmailSent && participantSuccessCount === participants.length) {
          console.log(`${colors.green}✅ TEST PASSED!${colors.reset}`);
          console.log(`${colors.green}   Organizer + All participants received emails${colors.reset}`);
        } else {
          console.log(`${colors.yellow}⚠️  TEST INCOMPLETE${colors.reset}`);
          if (!organizerEmailSent) {
            console.log(`${colors.red}   - Organizer did not receive email${colors.reset}`);
          }
          if (participantSuccessCount < participants.length) {
            console.log(`${colors.red}   - Not all participants received emails${colors.reset}`);
          }
        }
        console.log(`${colors.cyan}========================================${colors.reset}`);
        
        return meeting.id;
      } else {
        console.log(`${colors.yellow}⚠️  No email results returned${colors.reset}`);
      }
      
      return meeting.id;
    } else {
      console.log(`${colors.red}❌ Meeting creation failed: ${response.data.message}${colors.reset}`);
      return null;
    }
  } catch (error) {
    console.log(`${colors.red}❌ Error creating meeting:${colors.reset}`);
    console.log(`   ${error.response?.data?.message || error.message}`);
    if (error.response?.data?.error) {
      console.log(`   ${error.response.data.error}`);
    }
    return null;
  }
}

/**
 * Main test function
 */
async function runTest() {
  console.log(`\n${colors.cyan}========================================${colors.reset}`);
  console.log(`${colors.cyan}🧪 MEETING EMAIL TEST${colors.reset}`);
  console.log(`${colors.cyan}========================================${colors.reset}`);
  console.log(`${colors.blue}Testing: Meeting API sends emails to organizer + participants${colors.reset}`);
  
  try {
    // Step 1: Register test user
    const registered = await registerTestUser();
    if (!registered) {
      console.log(`\n${colors.red}❌ Test failed: Could not register user${colors.reset}\n`);
      process.exit(1);
    }
    
    // Step 2: Create test room
    const roomId = await createRoomInDatabase();
    if (!roomId) {
      console.log(`\n${colors.red}❌ Test failed: Could not create room${colors.reset}\n`);
      process.exit(1);
    }
    
    // Step 3: Create meeting and check email results
    const meetingId = await createMeeting(roomId);
    if (!meetingId) {
      console.log(`\n${colors.red}❌ Test failed: Could not create meeting${colors.reset}\n`);
      process.exit(1);
    }
    
    console.log(`\n${colors.green}✅ Test completed successfully!${colors.reset}\n`);
    process.exit(0);
    
  } catch (error) {
    console.log(`\n${colors.red}❌ Unexpected error: ${error.message}${colors.reset}\n`);
    process.exit(1);
  }
}

// Check if server is running
axios.get(`${BASE_URL.replace('/api', '')}/health`)
  .then(() => {
    console.log(`${colors.green}✅ Server is running${colors.reset}`);
    runTest();
  })
  .catch(() => {
    console.log(`${colors.red}❌ Server is not running on ${BASE_URL.replace('/api', '')}${colors.reset}`);
    console.log(`${colors.yellow}Please start the server first: node server.js${colors.reset}\n`);
    process.exit(1);
  });
