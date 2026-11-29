const admin = require('firebase-admin');
const { getConfig } = require('../config/env');
const { getSafeErrorMessage } = require('../utils/helpers');

let firebaseInitialized = false;

function normalizeDataPayload(data = {}) {
  const normalized = {};
  Object.entries(data || {}).forEach(([key, value]) => {
    if (value === undefined || value === null) {
      return;
    }
    normalized[String(key)] = String(value);
  });
  return normalized;
}

function resolveDeliveryStrategy(type, payload = {}) {
  const nowSeconds = Math.floor(Date.now() / 1000);
  const meetingId = payload.meetingId || payload.meeting_id;
  const collapseKey = meetingId ? `${type}:${meetingId}` : type;

  // Baseline defaults tuned for transactional push reliability.
  let ttlSeconds = 60 * 60;
  let androidPriority = 'high';
  let apnsPriority = '10';

  if (type === 'meeting_reminder') {
    // Reminders are time-sensitive; drop stale notifications if delayed over 15 minutes.
    ttlSeconds = 15 * 60;
  } else if (type === 'meeting_cancelled') {
    ttlSeconds = 24 * 60 * 60;
  } else if (type === 'meeting_created' || type === 'meeting_updated' || type === 'meeting_deleted') {
    ttlSeconds = 6 * 60 * 60;
  } else if (type === 'announcement') {
    ttlSeconds = 24 * 60 * 60;
    androidPriority = 'normal';
    apnsPriority = '5';
  }

  return {
    ttlSeconds,
    androidPriority,
    apnsPriority,
    collapseKey,
    apnsExpiration: String(nowSeconds + ttlSeconds),
  };
}

/**
 * Assemble common Android + APNs push envelope shared across single and multicast sends.
 */
function buildBaseMessage(title, body, data = {}, options = {}) {
  const payload = normalizeDataPayload(data);
  const type = payload.type || options.type || 'notification';
  const strategy = resolveDeliveryStrategy(type, payload);
  const collapseKey = options.collapseKey || strategy.collapseKey;
  const ttlMs = Math.max(0, Number(options.ttlSeconds ?? strategy.ttlSeconds) * 1000);

  return {
    data: {
      title,
      body,
      ...payload,
      click_action: 'FLUTTER_NOTIFICATION_CLICK',
    },
    android: {
      priority: strategy.androidPriority,
      collapseKey,
      ttl: ttlMs,
    },
    apns: {
      headers: {
        'apns-priority': strategy.apnsPriority,
        'apns-collapse-id': collapseKey,
        'apns-expiration': strategy.apnsExpiration,
      },
      payload: {
        aps: {
          alert: { title, body },
          contentAvailable: true,
          mutableContent: true,
          sound: 'default',
          badge: 1,
        },
      },
    },
  };
}

// Initialize Firebase Admin once from validated configuration.
try {
  const { firebase } = getConfig();
  if (firebase.projectId && firebase.privateKey && firebase.clientEmail) {
    admin.initializeApp({
      credential: admin.credential.cert({
        type: 'service_account',
        project_id: firebase.projectId,
        private_key_id: firebase.privateKeyId,
        private_key: firebase.privateKey,
        client_email: firebase.clientEmail,
        client_id: firebase.clientId,
        auth_uri: 'https://accounts.google.com/o/oauth2/auth',
        token_uri: 'https://oauth2.googleapis.com/token',
        auth_provider_x509_cert_url: 'https://www.googleapis.com/oauth2/v1/certs',
        client_x509_cert_url: `https://www.googleapis.com/robot/v1/metadata/x509/${firebase.clientEmail}`,
      }),
    });
    firebaseInitialized = true;
    console.log('✅ Firebase Admin initialized');
  } else {
    console.log('⚠️ Firebase credentials incomplete - Push notifications disabled');
  }
} catch (error) {
  console.error('❌ Firebase Admin initialization failed:', getSafeErrorMessage(error));
}

/**
 * Send push notification to a single device.
 */
async function sendNotification(fcmToken, title, body, data = {}, options = {}) {
  if (!firebaseInitialized) {
    throw new Error('Firebase not initialized');
  }
  if (!fcmToken) {
    throw new Error('No FCM token provided');
  }

  try {
    const message = {
      ...buildBaseMessage(title, body, data, options),
      token: fcmToken,
    };
    const response = await admin.messaging().send(message);
    console.log('✅ Notification sent successfully:', response);
    return response;
  } catch (error) {
    console.error('❌ Error sending notification:', getSafeErrorMessage(error));
    throw error;
  }
}

/**
 * Send push notifications to multiple devices.
 */
async function sendMulticastNotification(fcmTokens, title, body, data = {}, options = {}) {
  if (!firebaseInitialized) {
    throw new Error('Firebase not initialized');
  }
  if (!Array.isArray(fcmTokens) || fcmTokens.length === 0) {
    throw new Error('No FCM tokens provided');
  }

  const validTokens = fcmTokens.filter((token) => token && String(token).trim() !== '');
  if (validTokens.length === 0) {
    throw new Error('No valid FCM tokens');
  }

  try {
    const message = {
      ...buildBaseMessage(title, body, data, options),
      tokens: validTokens,
    };

    const response = await admin.messaging().sendEachForMulticast(message);
    console.log(`✅ Sent ${response.successCount} notifications out of ${validTokens.length}`);

    if (response.failureCount > 0) {
      response.responses.forEach((resp, idx) => {
        if (!resp.success) {
          console.error(`❌ Failed to send to token #${idx}:`, resp.error?.message || 'unknown error');
        }
      });
    }

    return response;
  } catch (error) {
    console.error('❌ Error sending multicast notification:', getSafeErrorMessage(error));
    throw error;
  }
}

module.exports = {
  admin,
  sendNotification,
  sendMulticastNotification,
};
