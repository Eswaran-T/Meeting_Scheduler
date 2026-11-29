const express = require('express');
const router = express.Router();
const axios = require('axios');
const { get, run, toTimestamp } = require('../database/db');
const { authenticateToken } = require('../middleware/auth');
const { getSafeErrorMessage } = require('../utils/helpers');

const M365_HTTP_TIMEOUT_MS = 15000;

// ============================================================================
// MICROSOFT 365 ACCOUNT LINKING
// ============================================================================
// Allows users to optionally link their Microsoft 365 accounts for:
// 1. One-way calendar sync (M365 → our app)
// 2. Email meeting detection (#meeting tag)
// 3. Sending invites via M365 email
// ============================================================================

/**
 * GET /api/m365/auth-url - Get Microsoft OAuth authorization URL
 * Returns the URL user should visit to authorize M365 access
 */
router.get('/auth-url', authenticateToken, (req, res) => {
    try {
        // Get M365 settings from system_settings
        const settings = get('SELECT m365_enabled, m365_client_id, m365_tenant_id, m365_redirect_uri FROM system_settings WHERE id = 1');
        
        if (!settings || !settings.m365_enabled) {
            return res.status(400).json({
                success: false,
                error: 'M365 integration not enabled',
                message: 'Microsoft 365 integration is not enabled on this server'
            });
        }

        if (!settings.m365_client_id || !settings.m365_tenant_id) {
            return res.status(500).json({
                success: false,
                error: 'M365 not configured',
                message: 'Microsoft 365 is not properly configured. Please contact administrator.'
            });
        }

        // Build Microsoft OAuth URL
        const authUrl = `https://login.microsoftonline.com/${settings.m365_tenant_id}/oauth2/v2.0/authorize?` +
            `client_id=${settings.m365_client_id}&` +
            `response_type=code&` +
            `redirect_uri=${encodeURIComponent(settings.m365_redirect_uri)}&` +
            `response_mode=query&` +
            `scope=${encodeURIComponent('openid email profile offline_access User.Read Calendars.Read Mail.Read')}&` +
            `state=${req.user.uid}`; // Pass user ID in state for verification

        res.json({
            success: true,
            data: {
                authUrl,
                message: 'Open this URL to authorize Microsoft 365 access'
            }
        });
    } catch (error) {
        console.error('Get M365 auth URL error:', getSafeErrorMessage(error));
        res.status(500).json({
            success: false,
            error: 'Failed to generate auth URL',
            message: getSafeErrorMessage(error)
        });
    }
});

/**
 * POST /api/m365/link - Complete M365 account linking
 * Called after user authorizes, with the authorization code
 */
router.post('/link', authenticateToken, async (req, res) => {
    try {
        const { code } = req.body;
        const uid = req.user.uid;

        if (!code) {
            return res.status(400).json({
                success: false,
                error: 'Authorization code required',
                message: 'Please provide the authorization code from Microsoft'
            });
        }

        // Get M365 settings
        const settings = get('SELECT m365_enabled, m365_client_id, m365_client_secret, m365_tenant_id, m365_redirect_uri FROM system_settings WHERE id = 1');
        
        if (!settings || !settings.m365_enabled || !settings.m365_client_id || !settings.m365_client_secret) {
            return res.status(500).json({
                success: false,
                error: 'M365 not configured',
                message: 'Microsoft 365 is not properly configured'
            });
        }

        // Exchange authorization code for access token
        const tokenResponse = await axios.post(
            `https://login.microsoftonline.com/${settings.m365_tenant_id}/oauth2/v2.0/token`,
            new URLSearchParams({
                client_id: settings.m365_client_id,
                client_secret: settings.m365_client_secret,
                code: code,
                redirect_uri: settings.m365_redirect_uri,
                grant_type: 'authorization_code'
            }),
            {
                headers: {
                    'Content-Type': 'application/x-www-form-urlencoded'
                },
                timeout: M365_HTTP_TIMEOUT_MS
            }
        );

        const { access_token, refresh_token, expires_in } = tokenResponse.data;

        // Get user info from Microsoft Graph
        const userInfoResponse = await axios.get('https://graph.microsoft.com/v1.0/me', {
            headers: {
                'Authorization': `Bearer ${access_token}`
            },
            timeout: M365_HTTP_TIMEOUT_MS
        });

        const m365Email = userInfoResponse.data.mail || userInfoResponse.data.userPrincipalName;

        // Calculate token expiry timestamp
        const now = toTimestamp(new Date());
        const tokenExpiry = now + expires_in;

        // Update user record with M365 info
        // Note: In production, you should encrypt the tokens before storing
        run(
            `UPDATE users SET 
                m365_linked = 1,
                m365_email = ?,
                m365_access_token = ?,
                m365_refresh_token = ?,
                m365_token_expiry = ?,
                m365_calendar_sync_enabled = 1,
                m365_email_sync_enabled = 1,
                m365_last_sync = NULL,
                m365_sync_error = NULL
             WHERE uid = ?`,
            [m365Email, access_token, refresh_token, tokenExpiry, uid]
        );

        // Log activity
        const user = get('SELECT email FROM users WHERE uid = ?', [uid]);
        run(
            `INSERT INTO activity_logs (user_id, user_email, action, target_type, target_id, description, timestamp)
             VALUES (?, ?, ?, ?, ?, ?, ?)`,
            [uid, user.email, 'link_m365', 'user', uid, `Linked Microsoft 365 account: ${m365Email}`, now]
        );

        res.json({
            success: true,
            message: 'Microsoft 365 account linked successfully',
            data: {
                m365Email,
                m365Linked: true,
                calendarSyncEnabled: true,
                emailSyncEnabled: true
            }
        });
    } catch (error) {
        const safeMsg = getSafeErrorMessage(error);
        console.error('Link M365 error:', safeMsg);
        
        // Handle specific OAuth errors without leaking raw Axios config/credentials
        if (error.response && error.response.data) {
            return res.status(400).json({
                success: false,
                error: 'M365 authorization failed',
                message: safeMsg
            });
        }

        res.status(500).json({
            success: false,
            error: 'Failed to link M365 account',
            message: safeMsg
        });
    }
});

/**
 * POST /api/m365/unlink - Unlink M365 account
 */
router.post('/unlink', authenticateToken, (req, res) => {
    try {
        const uid = req.user.uid;

        // Get current user data
        const user = get('SELECT * FROM users WHERE uid = ?', [uid]);
        
        if (!user || !user.m365_linked) {
            return res.status(400).json({
                success: false,
                error: 'No M365 account linked',
                message: 'You do not have a Microsoft 365 account linked'
            });
        }

        // Clear M365 data
        run(
            `UPDATE users SET 
                m365_linked = 0,
                m365_email = NULL,
                m365_access_token = NULL,
                m365_refresh_token = NULL,
                m365_token_expiry = NULL,
                m365_calendar_sync_enabled = 0,
                m365_email_sync_enabled = 0,
                m365_last_sync = NULL,
                m365_sync_error = NULL
             WHERE uid = ?`,
            [uid]
        );

        // Log activity
        const now = toTimestamp(new Date());
        run(
            `INSERT INTO activity_logs (user_id, user_email, action, target_type, target_id, description, timestamp)
             VALUES (?, ?, ?, ?, ?, ?, ?)`,
            [uid, user.email, 'unlink_m365', 'user', uid, 'Unlinked Microsoft 365 account', now]
        );

        res.json({
            success: true,
            message: 'Microsoft 365 account unlinked successfully'
        });
    } catch (error) {
        console.error('Unlink M365 error:', getSafeErrorMessage(error));
        res.status(500).json({
            success: false,
            error: 'Failed to unlink M365 account',
            message: getSafeErrorMessage(error)
        });
    }
});

/**
 * PUT /api/m365/sync-settings - Update M365 sync settings
 */
router.put('/sync-settings', authenticateToken, (req, res) => {
    try {
        const { calendar_sync_enabled, email_sync_enabled } = req.body;
        const uid = req.user.uid;

        // Get current user data
        const user = get('SELECT * FROM users WHERE uid = ?', [uid]);
        
        if (!user || !user.m365_linked) {
            return res.status(400).json({
                success: false,
                error: 'No M365 account linked',
                message: 'Please link your Microsoft 365 account first'
            });
        }

        const updateFields = [];
        const updateValues = [];

        if (calendar_sync_enabled !== undefined) {
            updateFields.push('m365_calendar_sync_enabled = ?');
            updateValues.push(calendar_sync_enabled ? 1 : 0);
        }
        if (email_sync_enabled !== undefined) {
            updateFields.push('m365_email_sync_enabled = ?');
            updateValues.push(email_sync_enabled ? 1 : 0);
        }

        if (updateFields.length > 0) {
            updateValues.push(uid);
            run(
                `UPDATE users SET ${updateFields.join(', ')} WHERE uid = ?`,
                updateValues
            );
        }

        const updatedUser = get('SELECT * FROM users WHERE uid = ?', [uid]);

        res.json({
            success: true,
            message: 'M365 sync settings updated successfully',
            data: {
                calendarSyncEnabled: updatedUser.m365_calendar_sync_enabled === 1,
                emailSyncEnabled: updatedUser.m365_email_sync_enabled === 1
            }
        });
    } catch (error) {
        console.error('Update M365 sync settings error:', getSafeErrorMessage(error));
        res.status(500).json({
            success: false,
            error: 'Failed to update sync settings',
            message: getSafeErrorMessage(error)
        });
    }
});

/**
 * POST /api/m365/refresh-token - Manually refresh M365 access token
 */
router.post('/refresh-token', authenticateToken, async (req, res) => {
    try {
        const uid = req.user.uid;

        // Get current user data
        const user = get('SELECT * FROM users WHERE uid = ?', [uid]);
        
        if (!user || !user.m365_linked || !user.m365_refresh_token) {
            return res.status(400).json({
                success: false,
                error: 'No M365 account linked',
                message: 'Please link your Microsoft 365 account first'
            });
        }

        // Get M365 settings
        const settings = get('SELECT m365_client_id, m365_client_secret, m365_tenant_id FROM system_settings WHERE id = 1');
        
        if (!settings || !settings.m365_client_id || !settings.m365_client_secret) {
            return res.status(500).json({
                success: false,
                error: 'M365 not configured',
                message: 'Microsoft 365 is not properly configured'
            });
        }

        // Refresh token
        const tokenResponse = await axios.post(
            `https://login.microsoftonline.com/${settings.m365_tenant_id}/oauth2/v2.0/token`,
            new URLSearchParams({
                client_id: settings.m365_client_id,
                client_secret: settings.m365_client_secret,
                refresh_token: user.m365_refresh_token,
                grant_type: 'refresh_token'
            }),
            {
                headers: {
                    'Content-Type': 'application/x-www-form-urlencoded'
                },
                timeout: M365_HTTP_TIMEOUT_MS
            }
        );

        const { access_token, refresh_token, expires_in } = tokenResponse.data;

        // Calculate token expiry timestamp
        const now = toTimestamp(new Date());
        const tokenExpiry = now + expires_in;

        // Update tokens
        run(
            `UPDATE users SET 
                m365_access_token = ?,
                m365_refresh_token = ?,
                m365_token_expiry = ?,
                m365_sync_error = NULL
             WHERE uid = ?`,
            [access_token, refresh_token || user.m365_refresh_token, tokenExpiry, uid]
        );

        res.json({
            success: true,
            message: 'Access token refreshed successfully',
            data: {
                tokenExpiry
            }
        });
    } catch (error) {
        const safeMsg = getSafeErrorMessage(error);
        console.error('Refresh M365 token error:', safeMsg);
        
        // If refresh failed, might need to re-link account
        if (error.response && error.response.data && error.response.data.error === 'invalid_grant') {
            // Clear M365 link as refresh token is invalid
            run(
                `UPDATE users SET 
                    m365_linked = 0,
                    m365_access_token = NULL,
                    m365_refresh_token = NULL,
                    m365_token_expiry = NULL,
                    m365_sync_error = 'Refresh token expired - please re-link your account'
                 WHERE uid = ?`,
                [req.user.uid]
            );

            return res.status(401).json({
                success: false,
                error: 'Refresh token expired',
                message: 'Your Microsoft 365 authorization has expired. Please re-link your account.',
                requiresRelink: true
            });
        }

        res.status(500).json({
            success: false,
            error: 'Failed to refresh token',
            message: safeMsg
        });
    }
});

/**
 * GET /api/m365/status - Get M365 link status
 */
router.get('/status', authenticateToken, (req, res) => {
    try {
        const user = get('SELECT m365_linked, m365_email, m365_token_expiry, m365_calendar_sync_enabled, m365_email_sync_enabled, m365_last_sync, m365_sync_error FROM users WHERE uid = ?', [req.user.uid]);

        if (!user) {
            return res.status(404).json({
                success: false,
                error: 'User not found'
            });
        }

        const now = toTimestamp(new Date());
        const isTokenExpired = Boolean(user.m365_token_expiry && user.m365_token_expiry < now);

        res.json({
            success: true,
            data: {
                linked: user.m365_linked === 1,
                m365Email: user.m365_email,
                calendarSyncEnabled: user.m365_calendar_sync_enabled === 1,
                emailSyncEnabled: user.m365_email_sync_enabled === 1,
                lastSync: user.m365_last_sync,
                syncError: user.m365_sync_error,
                tokenExpiry: user.m365_token_expiry,
                tokenExpired: isTokenExpired,
                needsRefresh: isTokenExpired
            }
        });
    } catch (error) {
        console.error('Get M365 status error:', getSafeErrorMessage(error));
        res.status(500).json({
            success: false,
            error: 'Failed to get M365 status',
            message: getSafeErrorMessage(error)
        });
    }
});

module.exports = router;
