const admin = require('firebase-admin');

// Initialize Firebase Admin (assuming default credentials from Firebase CLI)
admin.initializeApp();

async function createAdmin() {
  try {
    const userRecord = await admin.auth().createUser({
      email: 'admin@gmh-vtc.com',
      password: 'password123',
      displayName: 'Admin GMH',
    });
    console.log('Successfully created new admin user:', userRecord.uid);
  } catch (error) {
    if (error.code === 'auth/email-already-exists') {
      console.log('Admin user already exists. Updating password to password123...');
      const user = await admin.auth().getUserByEmail('admin@gmh-vtc.com');
      await admin.auth().updateUser(user.uid, { password: 'password123' });
      console.log('Password updated successfully.');
    } else {
      console.error('Error creating new user:', error);
    }
  }
}

createAdmin();
