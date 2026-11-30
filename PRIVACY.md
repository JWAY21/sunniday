# Privacy Policy for SUNniDAY

*Last updated: December 2026*

## Overview

SUNniDAY is designed with your privacy in mind. We believe in transparency and want you to understand exactly how your data is used.

## Data Collection and Usage

### Location Data
- **What we collect**: Either your iPhone's location (latitude, longitude, altitude), or a suburb or postcode you type in instead
- **Why**: To fetch UV index data for where you are
- **How it's used**: Coordinates are sent to the Open-Meteo weather API to retrieve UV data. If you type a place, that text is sent to Apple's geocoding service to turn it into coordinates
- **Storage**: The last known position, and any place you typed, are kept on your device so UV can load straight away next time

### Health Data
- **What we collect**: 
  - Fitzpatrick skin type (if available in Apple Health)
  - Birth year only, and only if you choose to import it (to calculate age factor)
  - Vitamin D history (for the History chart and modelled reserve)
- **Why**: To personalize vitamin D calculations
- **How it's used**: Read from and written to Apple HealthKit
- **Storage**: Stored securely in Apple Health on your device. If Apple Health isn't connected, your sessions are kept inside SUNniDAY on your device instead (encrypted while the device is locked), and you can copy them into Apple Health later

### User Preferences
- **What we collect**: Your selected skin type, clothing level, birth year (if not from Health)
- **Why**: To remember your preferences between app sessions
- **Storage**: Stored locally on your device using UserDefaults

## Third-Party Services

### Open-Meteo API
- **What we share**: Location coordinates only
- **Purpose**: Retrieve UV index and weather data
- **Their privacy**: No authentication required, no personal data collected
- **More info**: https://open-meteo.com/en/terms

### Apple geocoding
- **What we share**: Only the suburb or postcode you type, if you choose to type one
- **Purpose**: Find the coordinates of that place
- **Their privacy**: https://www.apple.com/legal/privacy/

## Data Storage

- **All data stays on your device**
- **No cloud storage or accounts**
- **No analytics or tracking**
- **No advertising identifiers**

## Permissions

### Location (Optional)
Used solely to fetch UV data for your current position. You can type a suburb or postcode instead

### Health (Optional)
- Read: Skin type, vitamin D history, and date of birth only if you tap Import (only the year is kept)
- Write: Vitamin D intake from sun exposure

### Notifications (Optional)
Local notifications only for:
- Sunrise/sunset times
- Sun exposure warnings

## Data Sharing

**We do not:**
- Collect personal information
- Track your usage
- Share data with advertisers
- Store data on external servers
- Use analytics services

## Children's Privacy

SUNniDAY does not knowingly collect data from children under 13. The app is designed for general use with health calculations suitable for all ages.

## Changes to This Policy

Any updates to this privacy policy will be reflected in the app's next update with an updated "Last updated" date.

## Open Source

SUNniDAY is open source. You can review the entire codebase at:
https://github.com/JWAY21/sunniday

## Contact

For privacy questions or concerns:
- Create an issue on GitHub
- The app is provided as-is with no warranty

## Your Rights

You can:
- Deny location access and type a suburb or postcode instead
- Deny health access (sessions are kept in the app on your device)
- Delete the app to remove all local data
- Review all code since it's open source

---

This privacy policy is released into the public domain alongside the app code.