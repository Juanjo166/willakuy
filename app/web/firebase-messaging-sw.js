// Service worker de notificaciones push en la web (Firebase Cloud Messaging).
// Muestra las notificaciones aunque la página esté cerrada; al tocarlas abre el enlace
// que envía /api/notificar (webpush.fcm_options.link).
// Los datos del proyecto están en firebase-config.js (ignorado por git; ver firebase-config.example.js).
// La versión debe coincidir con la que usa FlutterFire (firebase_core_web: supportedFirebaseJsSdkVersion).
importScripts('https://www.gstatic.com/firebasejs/13.1.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/13.1.0/firebase-messaging-compat.js');
importScripts('firebase-config.js');

if (self.FIREBASE_CONFIG && self.FIREBASE_CONFIG.projectId) {
  firebase.initializeApp(self.FIREBASE_CONFIG);
  firebase.messaging(); // con "notification" en el mensaje, el navegador la muestra solo
}
