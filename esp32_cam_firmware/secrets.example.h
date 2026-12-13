// Copy this file to secrets.h (same folder) and fill in your values.
// secrets.h is in .gitignore - never commit it.

#pragma once

// Wi-Fi the glasses join on boot
#define SECRET_WIFI_SSID      "Your_WiFi_SSID"
#define SECRET_WIFI_PASS      "Your_WiFi_Password"

// Backend PC on that Wi-Fi (can also be changed later from the glasses web page)
#define SECRET_SERVER_HOST    "192.168.1.100"

// Must match GLASSES_DEVICE_TOKEN in the backend .env
#define SECRET_DEVICE_TOKEN   "change-me"

// Password of the fallback hotspot "AI-Vision-Glasses" (min. 8 characters)
#define SECRET_AP_PASS        "change-me-too"

// Login for the glasses web hub (http://ai-glasses.local/) - the browser asks once
#define SECRET_HUB_USER       "admin"
#define SECRET_HUB_PASS       "change-me-three"
