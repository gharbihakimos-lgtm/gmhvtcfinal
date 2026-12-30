/* Firebase Cloud Messaging Service Worker — GMH VTC Client */
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyD2LmjXwy10k4LdbHOrGUc9QmlXGTGxXYk',
  authDomain: 'gmh-vtc-498613.firebaseapp.com',
  projectId: 'gmh-vtc-498613',
  storageBucket: 'gmh-vtc-498613.firebasestorage.app',
  messagingSenderId: '862351406885',
  appId: '1:862351406885:web:ddf7a31fab9aaddbf04ccc',
});

const messaging = firebase.messaging();
messaging.onBackgroundMessage((payload) => {
  const title = payload.notification?.title || 'GMH VTC';
  const options = {
    body: payload.notification?.body || '',
    icon: '/client/favicon.png',
    data: payload.data || {},
  };
  self.registration.showNotification(title, options);
});
