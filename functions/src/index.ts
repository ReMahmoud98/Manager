import { createHash, randomBytes, timingSafeEqual } from "node:crypto";

import { initializeApp } from "firebase-admin/app";
import { getAuth, UserRecord } from "firebase-admin/auth";
import {
  FieldValue,
  Timestamp,
  getFirestore,
} from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";

initializeApp();

const db = getFirestore();
const auth = getAuth();
const REGION = "us-central1";
const INVITE_LIFETIME_MS = 7 * 24 * 60 * 60 * 1000;
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

type InviteInput = {
  orgId?: unknown;
  email?: unknown;
  fullName?: unknown;
  phone?: unknown;
  jobTitle?: unknown;
};

function requireText(
  value: unknown,
  field: string,
  minLength: number,
  maxLength: number,
): string {
  if (typeof value !== "string") {
    throw new HttpsError("invalid-argument", `الحقل ${field} غير صالح.`);
  }

  const normalized = value.trim();
  if (normalized.length < minLength || normalized.length > maxLength) {
    throw new HttpsError("invalid-argument", `تحقق من قيمة الحقل ${field}.`);
  }
  return normalized;
}

function requireCaller(uid: string | undefined): string {
  if (!uid) {
    throw new HttpsError("unauthenticated", "يجب تسجيل الدخول أولاً.");
  }
  return uid;
}

function invitationDocumentId(email: string): string {
  return createHash("sha256").update(email).digest("hex");
}

function tokenMatches(token: string, storedHash: unknown): boolean {
  if (typeof storedHash !== "string" || !/^[a-f0-9]{64}$/i.test(storedHash)) {
    return false;
  }
  const actual = createHash("sha256").update(token).digest();
  const expected = Buffer.from(storedHash, "hex");
  return expected.length === actual.length && timingSafeEqual(actual, expected);
}

async function findExistingAccount(email: string): Promise<UserRecord | null> {
  try {
    return await auth.getUserByEmail(email);
  } catch (error) {
    const code = (error as { code?: string }).code;
    if (code === "auth/user-not-found") return null;
    throw error;
  }
}

export const createEmployeeInvite = onCall(
  { region: REGION, timeoutSeconds: 15, maxInstances: 20 },
  async (request) => {
    const callerUid = requireCaller(request.auth?.uid);
    const input = (request.data ?? {}) as InviteInput;
    const orgId = requireText(input.orgId, "معرّف المؤسسة", 1, 128);
    const email = requireText(input.email, "البريد الإلكتروني", 5, 254)
      .toLowerCase();
    const fullName = requireText(input.fullName, "اسم الموظف", 2, 100);
    const phone = requireText(input.phone ?? "", "رقم الهاتف", 0, 30);
    const jobTitle = requireText(input.jobTitle, "المسمى الوظيفي", 2, 80);

    if (!EMAIL_PATTERN.test(email)) {
      throw new HttpsError("invalid-argument", "صيغة البريد الإلكتروني غير صحيحة.");
    }

    const organizationRef = db.collection("organizations").doc(orgId);
    const callerMemberRef = organizationRef.collection("members").doc(callerUid);
    const callerMember = await callerMemberRef.get();

    if (!callerMember.exists || callerMember.get("status") !== "active") {
      throw new HttpsError("permission-denied", "لا تملك عضوية نشطة في المؤسسة.");
    }

    const callerRole = callerMember.get("role");
    if (!["owner", "admin", "manager"].includes(callerRole)) {
      throw new HttpsError("permission-denied", "لا تملك صلاحية إرسال الدعوات.");
    }

    const targetUser = await findExistingAccount(email);
    const inviteId = invitationDocumentId(email);
    const inviteRef = organizationRef.collection("invitations").doc(inviteId);
    const token = randomBytes(32).toString("base64url");
    const tokenHash = createHash("sha256").update(token).digest("hex");
    const now = Date.now();
    const expiresAt = Timestamp.fromMillis(now + INVITE_LIFETIME_MS);

    await db.runTransaction(async (transaction) => {
      const reads = [
        transaction.get(organizationRef),
        transaction.get(inviteRef),
      ];
      if (targetUser) {
        reads.push(
          transaction.get(organizationRef.collection("members").doc(targetUser.uid)),
          transaction.get(db.collection("users").doc(targetUser.uid)),
        );
      }

      const snapshots = await Promise.all(reads);
      const organization = snapshots[0];
      const existingInvite = snapshots[1];

      if (!organization.exists) {
        throw new HttpsError("not-found", "المؤسسة غير موجودة.");
      }

      if (targetUser) {
        const existingMembership = snapshots[2];
        const existingProfile = snapshots[3];
        if (existingMembership.exists) {
          throw new HttpsError(
            "already-exists",
            "هذا الحساب لديه عضوية مسجلة في المؤسسة.",
          );
        }
        if (
          existingProfile.exists &&
          existingProfile.get("orgId") !== orgId
        ) {
          throw new HttpsError(
            "failed-precondition",
            "هذا البريد مرتبط بمؤسسة أخرى.",
          );
        }
      }

      if (existingInvite.exists) {
        const status = existingInvite.get("status");
        const oldExpiry = existingInvite.get("expiresAt");
        if (status === "accepted") {
          throw new HttpsError(
            "already-exists",
            "سبق قبول دعوة لهذا البريد الإلكتروني.",
          );
        }
        if (
          status === "pending" &&
          oldExpiry instanceof Timestamp &&
          oldExpiry.toMillis() > now
        ) {
          throw new HttpsError(
            "already-exists",
            "توجد دعوة سارية لهذا البريد الإلكتروني بالفعل.",
          );
        }
      }

      transaction.set(inviteRef, {
        email,
        fullName,
        phone,
        jobTitle,
        role: "employee",
        status: "pending",
        tokenHash,
        createdBy: callerUid,
        createdAt: FieldValue.serverTimestamp(),
        expiresAt,
      });
    });

    return {
      inviteCode: `${orgId}|${inviteId}|${token}`,
      expiresAt: expiresAt.toDate().toISOString(),
      email,
    };
  },
);

export const acceptEmployeeInvite = onCall(
  { region: REGION, timeoutSeconds: 20, maxInstances: 20 },
  async (request) => {
    const uid = requireCaller(request.auth?.uid);
    const emailValue = request.auth?.token.email;
    if (
      typeof emailValue !== "string" ||
      request.auth?.token.email_verified !== true
    ) {
      throw new HttpsError(
        "failed-precondition",
        "تحقق من بريدك الإلكتروني قبل قبول الدعوة.",
      );
    }

    const inviteCode = requireText(
      (request.data as { inviteCode?: unknown } | undefined)?.inviteCode,
      "رمز الدعوة",
      40,
      512,
    );
    const parts = inviteCode.split("|");
    if (
      parts.length !== 3 ||
      !/^[A-Za-z0-9_-]{1,128}$/.test(parts[0]) ||
      !/^[a-f0-9]{64}$/i.test(parts[1]) ||
      parts[2].length < 32
    ) {
      throw new HttpsError("invalid-argument", "رمز الدعوة غير صالح.");
    }

    const [orgId, inviteId, token] = parts;
    const email = emailValue.trim().toLowerCase();
    const organizationRef = db.collection("organizations").doc(orgId);
    const inviteRef = organizationRef.collection("invitations").doc(inviteId);
    const memberRef = organizationRef.collection("members").doc(uid);
    const employeeRef = organizationRef.collection("employees").doc();
    const profileRef = db.collection("users").doc(uid);

    await db.runTransaction(async (transaction) => {
      const [organization, invitation, membership, profile] =
        await Promise.all([
          transaction.get(organizationRef),
          transaction.get(inviteRef),
          transaction.get(memberRef),
          transaction.get(profileRef),
        ]);

      if (!organization.exists || !invitation.exists) {
        throw new HttpsError("not-found", "الدعوة أو المؤسسة غير موجودة.");
      }
      if (membership.exists) {
        throw new HttpsError(
          "already-exists",
          "هذا الحساب مرتبط بعضوية حالية بالفعل.",
        );
      }
      if (profile.exists && profile.get("orgId") !== orgId) {
        throw new HttpsError(
          "failed-precondition",
          "هذا الحساب مرتبط بمؤسسة أخرى بالفعل.",
        );
      }

      const invitationData = invitation.data();
      if (
        !invitationData ||
        invitationData.status !== "pending" ||
        invitationData.email !== email
      ) {
        throw new HttpsError(
          "failed-precondition",
          "الدعوة غير نشطة أو لا تخص هذا البريد الإلكتروني.",
        );
      }

      const expiresAt = invitationData.expiresAt;
      if (
        !(expiresAt instanceof Timestamp) ||
        expiresAt.toMillis() <= Date.now()
      ) {
        throw new HttpsError("deadline-exceeded", "انتهت صلاحية الدعوة.");
      }
      if (!tokenMatches(token, invitationData.tokenHash)) {
        throw new HttpsError("permission-denied", "رمز الدعوة غير صحيح.");
      }

      const creatorUid = invitationData.createdBy;
      if (typeof creatorUid !== "string" || creatorUid.length === 0) {
        throw new HttpsError("failed-precondition", "بيانات منشئ الدعوة غير صالحة.");
      }
      const creatorMembership = await transaction.get(
        organizationRef.collection("members").doc(creatorUid),
      );
      if (
        !creatorMembership.exists ||
        creatorMembership.get("status") !== "active" ||
        !["owner", "admin", "manager"].includes(creatorMembership.get("role"))
      ) {
        throw new HttpsError(
          "permission-denied",
          "لم يعد منشئ الدعوة يملك صلاحية دعوة موظفين.",
        );
      }

      const fullName = requireText(
        invitationData.fullName,
        "اسم الموظف",
        2,
        100,
      );
      const phone =
        typeof invitationData.phone === "string" ? invitationData.phone : "";
      const jobTitle = requireText(
        invitationData.jobTitle,
        "المسمى الوظيفي",
        2,
        80,
      );

      transaction.create(employeeRef, {
        fullName,
        phone,
        jobTitle,
        email,
        uid,
        active: true,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.create(memberRef, {
        uid,
        email,
        displayName: fullName,
        role: "employee",
        status: "active",
        employeeId: employeeRef.id,
        createdAt: FieldValue.serverTimestamp(),
      });

      const profileData = {
        orgId,
        displayName: fullName,
        email,
        role: "employee",
      };
      if (profile.exists) {
        transaction.update(profileRef, profileData);
      } else {
        transaction.create(profileRef, profileData);
      }

      transaction.update(inviteRef, {
        status: "accepted",
        acceptedBy: uid,
        acceptedAt: FieldValue.serverTimestamp(),
        tokenHash: FieldValue.delete(),
      });
    });

    return { accepted: true, orgId };
  },
);
