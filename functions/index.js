/**
 * Firebase Cloud Functions v2 for ICRC Field Hospital
 * Function: createUserAccount
 * 
 * Allows Administrators to create Firebase Auth user accounts and Firestore staff profiles
 * without signing out the current Admin session on the Flutter client.
 */

const { onCall, HttpsError } = require("firebase-functions/v2/https");
const admin = require("firebase-admin");

admin.initializeApp();

exports.createUserAccount = onCall(async (request) => {
  // 1. Authentication check
  if (!request.auth) {
    throw new HttpsError(
      "unauthenticated",
      "Request must be authenticated to invoke Cloud Functions."
    );
  }

  // 2. Admin Role verification
  const callerUid = request.auth.uid;
  const callerDoc = await admin.firestore().collection("users").doc(callerUid).get();

  if (!callerDoc.exists || callerDoc.data().role !== "admin") {
    throw new HttpsError(
      "permission-denied",
      "Only system administrators can create new staff accounts."
    );
  }

  const { email, password, name, role, isActive } = request.data || {};

  if (!email || !password || !name || !role) {
    throw new HttpsError(
      "invalid-argument",
      "Email, password, name, and role are required."
    );
  }

  try {
    // 3. Create User in Firebase Auth using Firebase Admin SDK
    const userRecord = await admin.auth().createUser({
      email: email,
      password: password,
      displayName: name,
      disabled: isActive === false,
    });

    // 4. Save User Profile to Firestore 'users' collection
    const userProfile = {
      uid: userRecord.uid,
      name: name,
      email: email,
      role: role,
      isActive: isActive !== false,
      createdAt: new Date().toISOString(),
    };

    await admin.firestore().collection("users").doc(userRecord.uid).set(userProfile);

    return {
      success: true,
      user: userProfile,
    };
  } catch (error) {
    console.error("Error creating user account:", error);
    throw new HttpsError(
      "internal",
      error.message || "Failed to create user account"
    );
  }
});
