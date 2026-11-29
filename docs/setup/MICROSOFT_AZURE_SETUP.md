# Microsoft Azure AD Setup Guide for Your Organization Domain

## Overview
This app now uses **Microsoft Azure Active Directory** for authentication with **Your Organization domain** (`example.com`) and **Microsoft Graph API** for calendar integration.

## ✅ What's Been Converted

### From Google → To Microsoft:
| Feature | Before (Google) | Now (Microsoft) |
|---------|----------------|-----------------|
| Authentication | Google Sign-In | Azure AD / Microsoft Account |
| Calendar | Google Calendar API | Microsoft Graph Calendar API |
| User Profile | Google Profile | Microsoft Graph User Profile |
| Email Domain | Any Gmail | Your Organization domain (`@example.com`) |
| Identity Provider | Firebase Auth | Azure AD |
| Package | `google_sign_in` | `aad_oauth` ^1.0.1 |

---

## 📋 Azure AD App Registration

### Step 1: Access Azure Portal

1. Go to [Azure Portal](https://portal.azure.com/)
2. Sign in with your Microsoft account (Admin account for Your Organization)
3. Search for **"Azure Active Directory"**
4. Click **"App registrations"** in the left menu

### Step 2: Register New Application

1. Click **"+ New registration"**
2. Fill in the details:
   - **Name**: `Meeting Scheduler`
   - **Supported account types**: 
     - Select **"Accounts in this organizational directory only (Your Organization only - Single tenant)"**
   - **Redirect URI**: 
     - Platform: **Public client/native (mobile & desktop)**
     - URI: `msauth.com.example.meeting_scheduler://auth` (for iOS)
3. Click **"Register"**

**Note**: You'll add the Android redirect URI after getting the signature hash in Step 6.

### Step 3: Note Your Application IDs

After registration, you'll see:
- **Application (client) ID**: Copy this (e.g., `12345678-1234-1234-1234-123456789abc`)
- **Directory (tenant) ID**: Copy this (e.g., `87654321-4321-4321-4321-abcdefghijkl`)

**Update these in your app:**
- Open [lib/config/microsoft_auth_config.dart](lib/config/microsoft_auth_config.dart)
- Replace `YOUR_AZURE_CLIENT_ID` with your **Application (client) ID**

### Step 4: Configure Authentication

1. In your app registration, go to **"Authentication"**
2. Under **"Platform configurations"**, ensure you have:
   - **Mobile and desktop applications**
   - iOS Redirect URI: `msauth.com.example.meeting_scheduler://auth`
   - Android Redirect URI: Will be added after Step 6
3. Under **"Advanced settings"**:
   - **Allow public client flows**: **Yes**
4. Click **"Save"**

### Step 5: API Permissions

1. Go to **"API permissions"**
2. Click **"+ Add a permission"**
3. Select **"Microsoft Graph"**
4. Select **"Delegated permissions"**
5. Add these permissions:
   - ✅ `User.Read` - Read user profile
   - ✅ `Calendars.ReadWrite` - Read and write calendar events
   - ✅ `Mail.Send` - Send emails as user
   - ✅ `offline_access` - Maintain access to data
6. Click **"Add permissions"**
7. Click **"Grant admin consent for Your Organization"** (requires admin)

### Step 6: Get Signature Hash (Android Only) ✅ COMPLETED

**Your Debug Keystore Signature:**
- **SHA1 (Hex)**: `86:29:EB:26:FA:F0:3F:CE:8C:43:E9:FF:72:20:B7:4A:BD:A4:3F:31`
- **SHA1 (Base64)**: `YOUR_SIGNATURE_HASH`

**AndroidManifest.xml Updated:** ✅
- The signature hash has been added to [android/app/src/main/AndroidManifest.xml](android/app/src/main/AndroidManifest.xml)
- `android:exported="true"` added for Android 12+ compatibility

**Now Add Android Platform to Azure Portal:**

1. Go to [Azure Portal](https://portal.azure.com/) → Your App Registration → **"Authentication"**
2. Click **"+ Add a platform"** 
3. Select **"Android"**
4. Enter:
   - **Package name**: `com.example.meeting_scheduler`
   - **Signature hash**: `YOUR_SIGNATURE_HASH`
5. Azure will generate the redirect URI: `msauth://com.example.meeting_scheduler/YOUR_URL_ENCODED_SIGNATURE_HASH`
6. Click **"Configure"**
7. Click **"Save"**

**Alternative Method - Manual Redirect URI:**
- Under "Mobile and desktop applications", manually add:
- `msauth://com.example.meeting_scheduler/YOUR_SIGNATURE_HASH`

**⚠️ Important for Production:**
- This is your **DEBUG** signature hash
- For release builds, generate a new hash from your release keystore:
  ```powershell
  keytool -list -v -keystore your-release-key.keystore -alias your-key-alias
  ```
- Add the release signature hash to Azure Portal before deploying

### Step 7: Configure Tenant

If using custom domain (`example.com`):

1. In Azure AD, go to **"Custom domain names"**
2. Verify **example.com** is listed
3. In [lib/config/microsoft_auth_config.dart](lib/config/microsoft_auth_config.dart):
   ```dart
   static const String tenant = 'example.com';
   ```

Or use Tenant ID instead:
```dart
static const String tenant = 'YOUR_TENANT_ID';
```

---

## � Platform-Specific Configuration

### iOS Setup

The iOS redirect URI (`msauth.com.example.meeting_scheduler://auth`) was configured in Step 2 and Step 4.

**Verify Info.plist:**
- The iOS app's Info.plist should have the URL scheme configured
- This is typically auto-configured by the `aad_oauth` package

### Android Setup

Android requires additional signature hash configuration (completed in Step 6):

1. **Generate signature hash** using `gradlew signingReport`
2. **Convert SHA1 to Base64** format
3. **Update AndroidManifest.xml** with your hash:
   ```xml
   <data
       android:scheme="msauth"
       android:host="com.example.meeting_scheduler"
       android:path="/YOUR_SIGNATURE_HASH" />
   ```
4. **Register in Azure Portal**:
   - Add Android platform with package name and signature hash
   - Azure redirect URI format: `msauth://com.example.meeting_scheduler/YOUR_BASE64_HASH`

**Important**: For production releases, generate a new signature hash from your release keystore and add it to Azure Portal.

---

## �🔧 Backend API Updates

Your backend needs to verify Microsoft tokens instead of Google tokens.

### Update Backend Route

**Before (Google):**
```javascript
router.post('/auth/google', async (req, res) => {
  const { idToken } = req.body;
  // Verify Google ID token
});
```

**Now (Microsoft):**
```javascript
router.post('/auth/microsoft', async (req, res) => {
  const { accessToken } = req.body;
  // Verify Microsoft access token
});
```

### Install Microsoft Authentication Library

```bash
cd local_backend
npm install @azure/msal-node axios
```

### Implement Microsoft Token Verification

Create `local_backend/middleware/verifyMicrosoftToken.js`:

```javascript
const axios = require('axios');

async function verifyMicrosoftToken(accessToken) {
  try {
    // Get user profile from Microsoft Graph
    const response = await axios.get('https://graph.microsoft.com/v1.0/me', {
      headers: {
        'Authorization': `Bearer ${accessToken}`
      }
    });

    const user = response.data;
    
    // Verify user domain
    if (!user.mail || !user.mail.endsWith('@example.com')) {
      throw new Error('User is not from Your Organization domain');
    }

    return {
      email: user.mail,
      displayName: user.displayName,
      microsoftId: user.id,
    };
  } catch (error) {
    throw new Error('Invalid Microsoft token');
  }
}

module.exports = { verifyMicrosoftToken };
```

### Update Auth Route

```javascript
const { verifyMicrosoftToken } = require('../middleware/verifyMicrosoftToken');

router.post('/auth/microsoft', async (req, res) => {
  try {
    const { accessToken } = req.body;

    if (!accessToken) {
      return res.status(400).json({ error: 'Access token required' });
    }

    // Verify Microsoft token and get user info
    const microsoftUser = await verifyMicrosoftToken(accessToken);

    // Find or create user in database
    let user = await User.findOne({ email: microsoftUser.email });

    if (!user) {
      user = await User.create({
        email: microsoftUser.email,
        displayName: microsoftUser.displayName,
        microsoftId: microsoftUser.microsoftId,
        provider: 'microsoft',
      });
    }

    // Generate JWT token
    const jwtToken = generateJwtToken(user);

    res.json({
      token: jwtToken,
      user: {
        id: user._id,
        email: user.email,
        displayName: user.displayName,
        role: user.role,
      }
    });
  } catch (error) {
    console.error('Microsoft auth error:', error);
    res.status(401).json({ error: 'Authentication failed' });
  }
});
```

---

## 🚀 Testing

### 1. Install Dependencies
```powershell
flutter pub get
```

### 2. Update API Config
Edit [lib/config/api_config.dart](lib/config/api_config.dart):
```dart
static const String authMicrosoft = '/auth/microsoft';  // Add this
```

### 3. Run the App
```powershell
flutter run
```

### 4. Test Sign-In

1. Click **"Sign in with Microsoft"**
2. Browser will open
3. Sign in with Your Organization credentials:
   - Email: `yourname@example.com`
   - Password: Your Your Organization password
4. Grant permissions when prompted
5. You should be redirected back to the app

---

## 🎯 Features Available

### ✅ Working with Microsoft:
- Authentication with Your Organization domain
- User profile from Microsoft Graph
- Calendar integration (Outlook Calendar)
- Free/busy availability check
- Meeting invitations via email
- Offline support (same as before)
- Push notifications (Firebase still works)
- WebSocket real-time updates

### 📧 User Email Requirements:
- **Production**: `@example.com` domain
- **Example**: `john.doe@example.com`
- **Personal Microsoft accounts**: Not allowed by default (enforced by tenant)

### 🧪 Testing with Personal Microsoft Account

If you're testing with a personal Microsoft account (e.g., `eswaran.t.26@outlook.com`), you need to modify the Azure AD registration:

**Option 1: Allow Personal Accounts (Testing Only)**
1. Go to Azure Portal → Your App Registration → **Authentication**
2. Under **Supported account types**, change to:
   - **"Accounts in any organizational directory and personal Microsoft accounts"**
3. Update backend validation to temporarily accept personal accounts

**Option 2: Modify Backend Validation (Testing Only)**
Temporarily comment out the domain check in `local_backend/middleware/verifyMicrosoftToken.js`:

```javascript
// Verify user domain (COMMENTED FOR TESTING)
// if (!user.mail || !user.mail.endsWith('@example.com')) {
//   throw new Error('User is not from Your Organization domain');
// }
```

**For Production**: Revert these changes and ensure only `@example.com` accounts can authenticate.

---

## 🔍 Troubleshooting

### "AADSTS50020: User account from identity provider does not exist in tenant"
- User is not part of Your Organization Azure AD
- Contact your IT admin to add user to tenant
- **OR** If testing with personal account, change supported account types (see Testing section)

### "User is not from Your Organization domain" (Backend Error)
- Backend is rejecting non-Your Organization email addresses
- For testing with personal accounts, temporarily comment out domain validation in backend
- See "Testing with Personal Microsoft Account" section above

### "AADSTS65001: The user or administrator has not consented"
- Admin consent not granted
- Admin needs to grant consent in Azure Portal

### "Invalid client" or "Redirect URI mismatch"
- Check redirect URI in Azure Portal matches: `msauth.com.example.meeting_scheduler://auth`
- Ensure you updated [microsoft_auth_config.dart](lib/config/microsoft_auth_config.dart)

### Android: Authentication dialog doesn't open
- Check signature hash in AndroidManifest.xml
- Regenerate signature using `gradlew signingReport`

### iOS: "NSURLErrorDomain Code=-1003"
- Check Info.plist has correct URL scheme
- Run `pod install` in ios directory

### Backend: "Authentication failed"
- Verify backend is checking for `@example.com` domain
- Check Microsoft Graph API is accessible from backend

---

## 📝 Summary

**Your app now authenticates users from Your Organization domain** (`@example.com`) using Microsoft Azure AD.

### Next Steps:
1. ✅ Register app in Azure Portal
2. ✅ Update Client ID in [microsoft_auth_config.dart](lib/config/microsoft_auth_config.dart)
3. ✅ Update signature hash in AndroidManifest.xml
4. ✅ Update backend to verify Microsoft tokens
5. ✅ Test with Your Organization account
6. ✅ Deploy and distribute to students/faculty

**All other features remain the same:** Backend API, WebSocket, notifications, meetings, rooms, etc.
