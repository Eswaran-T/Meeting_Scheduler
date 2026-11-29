const axios = require('axios');
const { getConfig } = require('../config/env');
const { getSafeErrorMessage } = require('../utils/helpers');

const GRAPH_REQUEST_TIMEOUT_MS = 10000;

/**
 * Verify a Microsoft Graph access token and return normalized user profile fields.
 * Never logs the raw access token.
 * @param {string} accessToken - Microsoft access token supplied by the client
 * @returns {Promise<{uid: string, email: string, displayName: string, photoUrl: null}>}
 */
async function verifyMicrosoftToken(accessToken) {
  try {
    const response = await axios.get('https://graph.microsoft.com/v1.0/me', {
      headers: {
        Authorization: `Bearer ${accessToken}`,
      },
      timeout: GRAPH_REQUEST_TIMEOUT_MS,
    });

    const user = response.data || {};
    const email = user.mail || user.userPrincipalName;

    if (!email) {
      throw new Error('User email not found in Microsoft account');
    }

    // Enforce optional single-domain restriction when ALLOWED_DOMAIN is set.
    const { allowedDomain } = getConfig();
    if (allowedDomain && !String(email).toLowerCase().endsWith(`@${allowedDomain}`)) {
      throw new Error(`Only @${allowedDomain} emails are allowed`);
    }

    return {
      uid: user.id,
      email,
      displayName: user.displayName,
      photoUrl: null,
    };
  } catch (error) {
    if (error.response) {
      console.error('Microsoft Graph verification failed:', getSafeErrorMessage(error));
      throw new Error('Invalid Microsoft access token');
    }
    throw error;
  }
}

module.exports = { verifyMicrosoftToken };
