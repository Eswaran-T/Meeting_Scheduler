import 'app_config.dart';

class MicrosoftAuthConfig {
  // Azure AD Application (Client) ID loaded via --dart-define or .env.
  // NOTE: Client ID is a public mobile identifier; never embed a Client Secret in mobile apps.
  static String get clientId => AppConfig.microsoftClientId;

  // Tenant ID or Domain:
  //   - 'common': Allow any Microsoft account
  //   - 'organizations': Allow any organizational account
  //   - 'yourdomain.com' or Tenant GUID: Restrict to a specific tenant/domain
  static String get tenant => AppConfig.microsoftTenant;

  // Authority URL
  static String get authority => 'https://login.microsoftonline.com/$tenant';

  // Redirect URI configured in Azure Portal (matches platform bundle/package ID)
  static String get redirectUri => AppConfig.microsoftRedirectUri;

  // Scopes - permissions your app requests
  static const List<String> scopes = [
    'User.Read', // Read user profile
    'Calendars.ReadWrite', // Read/write calendar events
    'Mail.Send', // Send emails (for notifications)
    'offline_access', // Get refresh tokens
  ];

  // Microsoft Graph API endpoint
  static const String graphApiEndpoint = 'https://graph.microsoft.com/v1.0';

  // Configuration for MSAL
  static Map<String, dynamic> get msalConfig => {
    'client_id': clientId,
    'redirect_uri': redirectUri,
    'authority': authority,
    'scopes': scopes,
    'account_mode': 'SINGLE', // or 'MULTIPLE' for multiple accounts
  };
}
