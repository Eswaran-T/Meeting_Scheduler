# Security Guidelines

## ✅ What's Safe to Expose

### Public (Safe in Git)
- **Microsoft Client ID** in Flutter app
  - Safe public client identifier (passed via `--dart-define=MICROSOFT_CLIENT_ID=...`)
  - Used in `lib/config/microsoft_auth_config.dart`

- **Firebase Project ID** 
  - Public identifier for your Firebase project
  - Used in `android/app/google-services.json`

- **Package names and Bundle IDs**
  - `com.example.meeting_scheduler`
  - These are public app identifiers

- **Android SHA1 Signature Hash**
  - Public fingerprint of your keystore
  - Required for Azure and Firebase configuration

## 🔒 What Must Stay Private

### Never Commit These (Protected by .gitignore)

1. **`.env` file** (Backend)
   - `JWT_SECRET` - Token signing key
   - `FIREBASE_PRIVATE_KEY` - Service account private key
   - `SMTP_PASSWORD` - Outbound mail password (if authenticated)
   - `EXCHANGE_IMAP_PASSWORD` - Sync mailbox password / app password
   - Any API keys or credentials

2. **Keystores** (Android)
   - `release.keystore` - Production signing key
   - `debug.keystore` - Development signing key (auto-generated)

3. **Service Account JSON** (Firebase)
   - Firebase Admin SDK credentials
   - Contains private keys

4. **Database files**
   - `*.db` files contain user data
   - Stored in `local_backend/database/`

## 🛡️ Current Protection Status

### ✅ Protected
- [x] `.env` file gitignored in backend
- [x] `.env.example` provided as template
- [x] Database files gitignored
- [x] Node modules gitignored
- [x] Build artifacts gitignored

### ⚠️ Recommendations

1. **Rotate secrets if exposed**:
   - If you accidentally committed `.env`, rotate all secrets:
     - Generate new JWT_SECRET
     - Create new Firebase service account
     - Regenerate Microsoft Client Secret (if used)

2. **Use environment-specific configs**:
   - Development: Use test credentials
   - Production: Use production secrets
   - Never mix them

3. **Production keystore**:
   - Create a separate `release.keystore`
   - Store it securely (not in Git)
   - Document the password in a secure location

4. **Backend deployment**:
   - Use environment variables in production
   - Don't use `.env` file in production servers
   - Use secret management services (AWS Secrets, Azure Key Vault, etc.)

## 📋 Security Checklist Before Deployment

- [ ] All secrets in `.env` are production-ready
- [ ] `.env` is NOT committed to Git
- [ ] Production keystore created and secured
- [ ] Firebase private key secured
- [ ] JWT_SECRET is strong and unique
- [ ] ALLOWED_DOMAIN is correctly set to `example.com`
- [ ] All admin passwords changed from defaults
- [ ] Database backups configured
- [ ] HTTPS enabled in production
- [ ] CORS properly configured in backend

## 🔐 Current Sensitive Values Locations

### Backend (`local_backend/.env`)
```
JWT_SECRET=<random-secret>
FIREBASE_PRIVATE_KEY=<firebase-key>
SMTP_PASSWORD=<smtp-password>
EXCHANGE_IMAP_PASSWORD=<imap-password>
```

### Flutter App
```
lib/config/microsoft_auth_config.dart - Client ID (PUBLIC - OK)
android/app/google-services.json - Firebase config (PUBLIC - OK)
```

### NOT in Git (Good!)
```
local_backend/.env
android/app/release.keystore
*.db files
node_modules/
```

## 📞 What to Do If Secrets Are Exposed

1. **Immediately rotate the exposed secret**
2. **Remove the secret from Git history** (use BFG Repo Cleaner)
3. **Update all systems using the old secret**
4. **Review access logs** for unauthorized usage
5. **Document the incident** for security audit
