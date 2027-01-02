# **Privacy Policy – Namma Wallet**

**Last Updated: [02-01-2027]**

Namma Wallet (“we”, “our”, “the app”) is an open-source Flutter application built by the Flutter Chennai Community. The app helps users automatically create tickets or events by processing SMS and notifications **entirely on your device**.
We care about your privacy and are committed to transparency in how the app works and what data it handles.

---

## **1. Data Collection and Use**

### **1.1 SMS Data**

* The app reads selected SMS messages for the sole purpose of extracting relevant information to create tickets or events.
* SMS content is processed **entirely on your device**.
* **No SMS data is transmitted, stored on external servers, or shared with anyone.**

### **1.2 Notification Data**

* The app accesses specific app notifications if permission is granted.
* The purpose is to detect relevant notifications (e.g., ticket updates, transactions, travel confirmations) and create events.
* Notification data is **never uploaded** or shared outside the device.

### **1.3 Camera Access**

* Camera permission is used only for features like scanning (QR codes, receipts, etc.) depending on the app features.
* No images or video data leave your device.

### **1.4 Internet Access**

* Ticket extraction and parsing work **fully offline** and require no network access. The app contacts the internet for actions you start (TNSTC PNR lookups send the supplied PNR to TNSTC, loading the contributors list, and fetching remote .pkpass files) and to check for app updates (see section 6). It does **not** send SMS or notification data anywhere.
* Apart from the PNR you enter for a lookup, the app does **not** send your ticket, SMS or notification data over the internet.

---

## **2. Your Tickets and Messages Stay on Your Device**

* All SMS, notification, and generated ticket/event data remains on your device.
* All text processing happens on your device.
* The app does **not** use analytics, advertising or tracking, and does not process your tickets on a server.
* The app uses two outside services only to deliver app updates. Section 6 lists what they receive.

---

## **3. Open Source Transparency**

Namma Wallet is fully open-source.
The complete source code is publicly available at:

**[https://github.com/Namma-Flutter/namma_wallet](https://github.com/Namma-Flutter/namma_wallet)**

Anyone can review, verify, or contribute to the code, ensuring full transparency regarding privacy and data handling.

---

## **4. Permissions We Request**

| Permission                  | Why We Need It                                      | Data Sent to Server? |
| --------------------------- | --------------------------------------------------- | -------------------- |
| **Read SMS**                | To extract details and create tickets/events        | No                   |
| **Notification Access**     | To process relevant notifications                   | No                   |
| **Camera**                  | For scanning-based features (if used)               | No                   |
| **Internet**                | For PNR lookups, contributors, remote .pkpass fetches, and app updates | Supplied PNR sent to TNSTC; update services receive the data in section 6; no SMS or notification data sent |
| **Storage (if applicable)** | To store generated tickets                                | No                   |

---

## **5. Data Retention**

* All data (SMS-derived fields, notifications, tickets) remains stored locally on your device.
* You may clear the app’s data at any time to remove everything.

---

## **6. Third-Party Services**

* The app does **not** use third-party analytics, advertising or tracking SDKs.
* The app uses two services to deliver fixes without a store update:

| Service | Why | What it receives |
| --- | --- | --- |
| **Shorebird** | Downloads app fixes | A random install ID, the app version, the device platform, and a short error if a fix fails |
| **Firebase Cloud Messaging (Google)** | Tells the app silently that a fix is ready | A push token for this install of the app, and basic app and device information |

* Like any internet service, both also see your IP address when the app connects.
* Neither service receives your tickets, SMS, notifications or images.
* Uninstalling the app or clearing its data removes the install ID and push token from your device.

---

## **7. Children’s Privacy**

We do not target or knowingly collect data from children under 13.

---

## **8. Changes to This Privacy Policy**

We may update this Privacy Policy when necessary. Any updates will be reflected in this page.

---

## **9. Contact Us**

For questions or suggestions regarding this Privacy Policy, please contact:
**Flutter Chennai Community**
GitHub: [https://github.com/Namma-Flutter/namma_wallet](https://github.com/Namma-Flutter/namma_wallet)

