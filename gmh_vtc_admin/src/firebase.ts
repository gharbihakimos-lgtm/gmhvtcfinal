import { initializeApp } from 'firebase/app';
import { getAuth } from 'firebase/auth';
import { getFirestore } from 'firebase/firestore';

const firebaseConfig = {
  apiKey: 'AIzaSyA3vGkgsIBximMbbwkhx_6BgwQoSfgim04',
  authDomain: 'gmh-vtc-498613.firebaseapp.com',
  projectId: 'gmh-vtc-498613',
  storageBucket: 'gmh-vtc-498613.firebasestorage.app',
  messagingSenderId: '862351406885',
  appId: '1:862351406885:web:ddf7a31fab9aaddbf04ccc',
};

const app = initializeApp(firebaseConfig);
export const auth = getAuth(app);
export const db = getFirestore(app);