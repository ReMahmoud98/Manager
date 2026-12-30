import { createHash, randomBytes, timingSafeEqual } from "node:crypto";

import { initializeApp } from "firebase-admin/app";
import { getAuth, UserRecord } from "firebase-admin/auth";
import {
  FieldValue,
  Timestamp,
  getFirestore,
} from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import {
  onDocumentCreated,
  onDocumentUpdated,
} from "firebase-functions/v2/firestore";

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
    const targetUser = await findExistingAccount(email);
    const inviteId = invitationDocumentId(email);
    const inviteRef = organizationRef.collection("invitations").doc(inviteId);
    const auditRef = organizationRef.collection("auditLogs").doc();
    const token = randomBytes(32).toString("base64url");
    const tokenHash = createHash("sha256").update(token).digest("hex");
    const now = Date.now();
    const expiresAt = Timestamp.fromMillis(now + INVITE_LIFETIME_MS);

    await db.runTransaction(async (transaction) => {
      const reads = [
        transaction.get(organizationRef),
        transaction.get(inviteRef),
        transaction.get(callerMemberRef),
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
      const callerMember = snapshots[2];

      if (!organization.exists) {
        throw new HttpsError("not-found", "المؤسسة غير موجودة.");
      }
      if (!callerMember.exists || callerMember.get("status") !== "active") {
        throw new HttpsError("permission-denied", "لا تملك عضوية نشطة في المؤسسة.");
      }
      const callerRole = callerMember.get("role");
      if (!["owner", "admin", "manager"].includes(callerRole)) {
        throw new HttpsError("permission-denied", "لا تملك صلاحية إرسال الدعوات.");
      }

      if (targetUser) {
        const existingMembership = snapshots[3];
        const existingProfile = snapshots[4];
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
      transaction.create(auditRef, {
        action: "employee.invite.created",
        actorUid: callerUid,
        invitationId: inviteId,
        createdAt: FieldValue.serverTimestamp(),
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
    const auditRef = organizationRef.collection("auditLogs").doc();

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
      transaction.create(auditRef, {
        action: "employee.invite.accepted",
        actorUid: uid,
        employeeId: employeeRef.id,
        invitationId: inviteId,
        createdAt: FieldValue.serverTimestamp(),
      });
    });

    return { accepted: true, orgId };
  },
);


export const revokeEmployeeInvite = onCall(
  { region: REGION, timeoutSeconds: 15, maxInstances: 20 },
  async (request) => {
    const callerUid = requireCaller(request.auth?.uid);
    const orgId = requireText(
      (request.data as { orgId?: unknown } | undefined)?.orgId,
      "معرّف المؤسسة",
      1,
      128,
    );
    const email = requireText(
      (request.data as { email?: unknown } | undefined)?.email,
      "البريد الإلكتروني",
      5,
      254,
    ).toLowerCase();

    if (!EMAIL_PATTERN.test(email)) {
      throw new HttpsError("invalid-argument", "صيغة البريد الإلكتروني غير صحيحة.");
    }
    const organizationRef = db.collection("organizations").doc(orgId);
    const callerMemberRef = organizationRef.collection("members").doc(callerUid);
    const invitationId = invitationDocumentId(email);
    const invitationRef =
      organizationRef.collection("invitations").doc(invitationId);
    const auditRef = organizationRef.collection("auditLogs").doc();

    await db.runTransaction(async (transaction) => {
      const [invitation, callerMember] = await Promise.all([
        transaction.get(invitationRef),
        transaction.get(callerMemberRef),
      ]);
      if (
        !callerMember.exists ||
        callerMember.get("status") !== "active" ||
        !["owner", "admin", "manager"].includes(callerMember.get("role"))
      ) {
        throw new HttpsError("permission-denied", "لا تملك صلاحية إلغاء الدعوات.");
      }
      const callerRole = callerMember.get("role");
      if (!invitation.exists) {
        throw new HttpsError("not-found", "لا توجد دعوة لهذا البريد الإلكتروني.");
      }
      if (invitation.get("status") !== "pending") {
        throw new HttpsError(
          "failed-precondition",
          "الدعوة لم تعد معلّقة ولا يمكن إلغاؤها.",
        );
      }
      if (
        callerRole === "manager" &&
        invitation.get("createdBy") !== callerUid
      ) {
        throw new HttpsError(
          "permission-denied",
          "يمكن للمدير إلغاء الدعوات التي أنشأها فقط.",
        );
      }

      transaction.update(invitationRef, {
        status: "revoked",
        revokedBy: callerUid,
        revokedAt: FieldValue.serverTimestamp(),
        tokenHash: FieldValue.delete(),
      });
      transaction.create(auditRef, {
        action: "employee.invite.revoked",
        actorUid: callerUid,
        invitationId,
        createdAt: FieldValue.serverTimestamp(),
      });
    });

    return { revoked: true };
  },
);

type PayrollInput = {
  orgId?: unknown;
  employeeId?: unknown;
  period?: unknown;
  basePayCents?: unknown;
  bonusCents?: unknown;
  deductionCents?: unknown;
  note?: unknown;
};

function requireCents(value: unknown, field: string, allowZero = true): number {
  if (
    typeof value !== "number" ||
    !Number.isSafeInteger(value) ||
    value < (allowZero ? 0 : 1) ||
    value > 100_000_000_000
  ) {
    throw new HttpsError("invalid-argument", `قيمة ${field} غير صالحة.`);
  }
  return value;
}

function payrollRecordId(employeeId: string, period: string): string {
  return createHash("sha256")
    .update(employeeId + ":" + period)
    .digest("hex");
}

export const createPayrollRecord = onCall(
  { region: REGION, timeoutSeconds: 20, maxInstances: 20 },
  async (request) => {
    const callerUid = requireCaller(request.auth?.uid);
    const input = (request.data ?? {}) as PayrollInput;
    const orgId = requireText(input.orgId, "معرّف المؤسسة", 1, 128);
    const employeeId = requireText(input.employeeId, "الموظف", 1, 128);
    const period = requireText(input.period, "فترة الراتب", 7, 7);
    if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(period)) {
      throw new HttpsError("invalid-argument", "اختر شهرًا صحيحًا للراتب.");
    }

    const basePayCents = requireCents(input.basePayCents, "الراتب الأساسي", false);
    const bonusCents = requireCents(input.bonusCents ?? 0, "المكافآت");
    const deductionCents = requireCents(input.deductionCents ?? 0, "الخصومات");
    const grossCents = basePayCents + bonusCents;
    const netCents = grossCents - deductionCents;
    if (!Number.isSafeInteger(grossCents) || netCents < 0) {
      throw new HttpsError(
        "invalid-argument",
        "لا يمكن أن تتجاوز الخصومات مجموع الراتب والمكافآت.",
      );
    }
    const note =
      typeof input.note === "string"
        ? input.note.trim().slice(0, 500)
        : "";

    const organizationRef = db.collection("organizations").doc(orgId);
    const callerMemberRef = organizationRef.collection("members").doc(callerUid);
    const employeeRef = organizationRef.collection("employees").doc(employeeId);
    const payrollId = payrollRecordId(employeeId, period);
    const payrollRef = organizationRef.collection("payroll").doc(payrollId);
    const auditRef = organizationRef.collection("auditLogs").doc();

    await db.runTransaction(async (transaction) => {
      const [employee, existing, callerMember] = await Promise.all([
        transaction.get(employeeRef),
        transaction.get(payrollRef),
        transaction.get(callerMemberRef),
      ]);

      if (
        !callerMember.exists ||
        callerMember.get("status") !== "active" ||
        !["owner", "admin", "manager"].includes(callerMember.get("role"))
      ) {
        throw new HttpsError("permission-denied", "لا تملك صلاحية إدارة الرواتب.");
      }
      if (!employee.exists) {
        throw new HttpsError("not-found", "سجل الموظف غير موجود.");
      }
      if (existing.exists) {
        throw new HttpsError(
          "already-exists",
          "يوجد سجل راتب لهذا الموظف في الشهر المحدد.",
        );
      }

      const employeeData = employee.data() ?? {};
      if (employeeData.active !== true) {
        throw new HttpsError(
          "failed-precondition",
          "لا يمكن تسجيل راتب لموظف غير نشط.",
        );
      }
      const employeeName = requireText(
        employeeData.fullName,
        "اسم الموظف",
        2,
        100,
      );
      const employeeUid =
        typeof employeeData.uid === "string" ? employeeData.uid : null;

      transaction.create(payrollRef, {
        employeeId,
        employeeName,
        ...(employeeUid ? { uid: employeeUid } : {}),
        period,
        currency: "ILS",
        basePayCents,
        bonusCents,
        deductionCents,
        grossCents,
        netCents,
        note,
        status: "pending",
        createdBy: callerUid,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.create(auditRef, {
        action: "payroll.created",
        actorUid: callerUid,
        payrollId,
        employeeId,
        period,
        netCents,
        createdAt: FieldValue.serverTimestamp(),
      });
    });

    return { payrollId, period, netCents };
  },
);

export const markPayrollPaid = onCall(
  { region: REGION, timeoutSeconds: 15, maxInstances: 20 },
  async (request) => {
    const callerUid = requireCaller(request.auth?.uid);
    const orgId = requireText(
      (request.data as { orgId?: unknown } | undefined)?.orgId,
      "معرّف المؤسسة",
      1,
      128,
    );
    const payrollId = requireText(
      (request.data as { payrollId?: unknown } | undefined)?.payrollId,
      "سجل الراتب",
      1,
      128,
    );

    const organizationRef = db.collection("organizations").doc(orgId);
    const callerMemberRef = organizationRef.collection("members").doc(callerUid);
    const payrollRef = organizationRef.collection("payroll").doc(payrollId);
    const auditRef = organizationRef.collection("auditLogs").doc();

    await db.runTransaction(async (transaction) => {
      const [record, callerMember] = await Promise.all([
        transaction.get(payrollRef),
        transaction.get(callerMemberRef),
      ]);
      if (
        !callerMember.exists ||
        callerMember.get("status") !== "active" ||
        !["owner", "admin", "manager"].includes(callerMember.get("role"))
      ) {
        throw new HttpsError("permission-denied", "لا تملك صلاحية صرف الرواتب.");
      }
      if (!record.exists) {
        throw new HttpsError("not-found", "سجل الراتب غير موجود.");
      }
      if (record.get("status") !== "pending") {
        throw new HttpsError(
          "failed-precondition",
          "تمت معالجة سجل الراتب مسبقًا.",
        );
      }

      transaction.update(payrollRef, {
        status: "paid",
        paidBy: callerUid,
        paidAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.create(auditRef, {
        action: "payroll.marked_paid",
        actorUid: callerUid,
        payrollId,
        createdAt: FieldValue.serverTimestamp(),
      });
    });

    return { payrollId, status: "paid" };
  },
);

type SystemAuditInput = {
  action: string;
  actorUid?: string;
  entityType: string;
  entityId: string;
  details?: Record<string, string | number | boolean | null>;
};

async function writeSystemAuditLog(
  orgId: string,
  eventKey: string,
  entry: SystemAuditInput,
): Promise<void> {
  const auditId = createHash("sha256")
    .update([orgId, eventKey].join(":"))
    .digest("hex");
  const auditRef = db
    .collection("organizations")
    .doc(orgId)
    .collection("auditLogs")
    .doc(auditId);

  await db.runTransaction(async (transaction) => {
    const existing = await transaction.get(auditRef);
    if (existing.exists) return;

    transaction.create(auditRef, {
      action: entry.action,
      entityType: entry.entityType,
      entityId: entry.entityId,
      ...(entry.actorUid ? { actorUid: entry.actorUid } : {}),
      ...(entry.details ? { details: entry.details } : {}),
      createdAt: FieldValue.serverTimestamp(),
    });
  });
}

type NotificationInput = {
  uid: string;
  type: string;
  title: string;
  body: string;
  entityType: string;
  entityId: string;
};

async function writeUserNotification(
  orgId: string,
  eventKey: string,
  notification: NotificationInput,
): Promise<void> {
  const notificationId = createHash("sha256")
    .update([orgId, notification.uid, eventKey].join(":"))
    .digest("hex");
  const notificationRef = db
    .collection("organizations")
    .doc(orgId)
    .collection("notifications")
    .doc(notificationId);

  await db.runTransaction(async (transaction) => {
    const existing = await transaction.get(notificationRef);
    if (existing.exists) return;

    transaction.create(notificationRef, {
      ...notification,
      read: false,
      createdAt: FieldValue.serverTimestamp(),
    });
  });
}

export const notifyManagersOfLeaveRequest = onDocumentCreated(
  {
    document: "organizations/{orgId}/leaves/{leaveId}",
    region: REGION,
    maxInstances: 20,
  },
  async (event) => {
    const data = event.data?.data();
    if (!data) return;

    const orgId = event.params.orgId;
    const leaveId = event.params.leaveId;
    const employeeName =
      typeof data.employeeName === "string" ? data.employeeName : "أحد الموظفين";

    await writeSystemAuditLog(orgId, `leave-created:${leaveId}`, {
      action: "leave.created",
      actorUid: typeof data.uid === "string" ? data.uid : undefined,
      entityType: "leave",
      entityId: leaveId,
      details: {
        status: typeof data.status === "string" ? data.status : "pending",
      },
    });

    const members = await db
      .collection("organizations")
      .doc(orgId)
      .collection("members")
      .where("status", "==", "active")
      .get();

    const managers = members.docs.filter(
      (member) =>
        member.id !== data.uid &&
        ["owner", "admin", "manager"].includes(member.get("role")),
    );

    await Promise.all(
      managers.map((manager) =>
        writeUserNotification(orgId, `leave-created:${leaveId}`, {
          uid: manager.id,
          type: "leave.request",
          title: "طلب إجازة جديد",
          body: `${employeeName} أرسل طلب إجازة للمراجعة.`,
          entityType: "leave",
          entityId: leaveId,
        }),
      ),
    );
  },
);

export const notifyEmployeeOfLeaveDecision = onDocumentUpdated(
  {
    document: "organizations/{orgId}/leaves/{leaveId}",
    region: REGION,
    maxInstances: 20,
  },
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after) return;
    if (
      before.status !== "pending" ||
      !["approved", "rejected"].includes(String(after.status)) ||
      typeof after.uid !== "string"
    ) {
      return;
    }

    const orgId = event.params.orgId;
    const leaveId = event.params.leaveId;
    const approved = after.status === "approved";

    await writeSystemAuditLog(orgId, `leave-decision:${leaveId}`, {
      action: approved ? "leave.approved" : "leave.rejected",
      actorUid: typeof after.reviewedBy === "string" ? after.reviewedBy : undefined,
      entityType: "leave",
      entityId: leaveId,
    });

    await writeUserNotification(orgId, `leave-decision:${leaveId}`, {
      uid: after.uid,
      type: "leave.decision",
      title: approved ? "تمت الموافقة على الإجازة" : "تم رفض طلب الإجازة",
      body: approved
        ? "تم اعتماد طلب الإجازة من إدارة المؤسسة."
        : "تم رفض طلب الإجازة من إدارة المؤسسة.",
      entityType: "leave",
      entityId: leaveId,
    });
  },
);

export const notifyEmployeeOfPayrollRecord = onDocumentCreated(
  {
    document: "organizations/{orgId}/payroll/{payrollId}",
    region: REGION,
    maxInstances: 20,
  },
  async (event) => {
    const data = event.data?.data();
    if (!data || typeof data.uid !== "string") return;

    const orgId = event.params.orgId;
    const payrollId = event.params.payrollId;
    const period = typeof data.period === "string" ? data.period : "";

    await writeUserNotification(orgId, `payroll-created:${payrollId}`, {
      uid: data.uid,
      type: "payroll.created",
      title: "تم تسجيل راتب جديد",
      body: period.length === 0 ? "تم تسجيل سجل راتب جديد لحسابك." : `تم تسجيل راتبك عن فترة ${period}.`,
      entityType: "payroll",
      entityId: payrollId,
    });
  },
);

export const notifyEmployeeWhenPayrollPaid = onDocumentUpdated(
  {
    document: "organizations/{orgId}/payroll/{payrollId}",
    region: REGION,
    maxInstances: 20,
  },
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (
      !before ||
      !after ||
      before.status !== "pending" ||
      after.status !== "paid" ||
      typeof after.uid !== "string"
    ) {
      return;
    }

    const orgId = event.params.orgId;
    const payrollId = event.params.payrollId;
    const period = typeof after.period === "string" ? after.period : "";

    await writeUserNotification(orgId, `payroll-paid:${payrollId}`, {
      uid: after.uid,
      type: "payroll.paid",
      title: "تم توثيق صرف الراتب",
      body: period.length === 0
        ? "تم تحديث حالة سجل راتبك إلى مدفوع."
        : `تم تحديث حالة راتبك عن فترة ${period} إلى مدفوع.`,
      entityType: "payroll",
      entityId: payrollId,
    });
  },
);

export const auditAttendanceCreated = onDocumentCreated(
  {
    document: "organizations/{orgId}/attendance/{recordId}",
    region: REGION,
    maxInstances: 20,
  },
  async (event) => {
    const data = event.data?.data();
    if (!data) return;

    const orgId = event.params.orgId;
    const recordId = event.params.recordId;
    await writeSystemAuditLog(orgId, `attendance-created:${recordId}`, {
      action: "attendance.checked_in",
      actorUid: typeof data.recordedBy === "string" ? data.recordedBy : undefined,
      entityType: "attendance",
      entityId: recordId,
      details: {
        dateKey: typeof data.dateKey === "string" ? data.dateKey : "",
        employeeName:
          typeof data.employeeName === "string" ? data.employeeName : "",
      },
    });
  },
);

export const auditAttendanceCheckedOut = onDocumentUpdated(
  {
    document: "organizations/{orgId}/attendance/{recordId}",
    region: REGION,
    maxInstances: 20,
  },
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after) return;
    if (before.checkOutAt != null || after.checkOutAt == null) return;

    const orgId = event.params.orgId;
    const recordId = event.params.recordId;
    await writeSystemAuditLog(orgId, `attendance-checked-out:${recordId}`, {
      action: "attendance.checked_out",
      // The employee or a manager may perform checkout; the document
      // does not identify the caller of this update.
      entityType: "attendance",
      entityId: recordId,
      details: {
        dateKey: typeof after.dateKey === "string" ? after.dateKey : "",
        employeeName:
          typeof after.employeeName === "string" ? after.employeeName : "",
      },
    });
  },
);

export const auditExpenseCreated = onDocumentCreated(
  {
    document: "organizations/{orgId}/expenses/{expenseId}",
    region: REGION,
    maxInstances: 20,
  },
  async (event) => {
    const data = event.data?.data();
    if (!data) return;

    const orgId = event.params.orgId;
    const expenseId = event.params.expenseId;
    await writeSystemAuditLog(orgId, `expense-created:${expenseId}`, {
      action: "expense.created",
      actorUid: typeof data.createdBy === "string" ? data.createdBy : undefined,
      entityType: "expense",
      entityId: expenseId,
      details: {
        category: typeof data.category === "string" ? data.category : "",
        amount: typeof data.amount === "number" ? data.amount : 0,
        currency: "ILS",
      },
    });
  },
);

export const auditEmployeeDocumentUploaded = onDocumentCreated(
  {
    document:
      "organizations/{orgId}/employees/{employeeId}/documents/{documentId}",
    region: REGION,
    maxInstances: 20,
  },
  async (event) => {
    const data = event.data?.data();
    if (!data) return;

    const orgId = event.params.orgId;
    const documentId = event.params.documentId;
    await writeSystemAuditLog(orgId, `employee-document:${documentId}`, {
      action: "employee.document.uploaded",
      actorUid: typeof data.uploadedBy === "string" ? data.uploadedBy : undefined,
      entityType: "employee.document",
      entityId: documentId,
      details: {
        fileName: typeof data.fileName === "string" ? data.fileName : "",
        contentType:
          typeof data.contentType === "string" ? data.contentType : "",
        sizeBytes: typeof data.sizeBytes === "number" ? data.sizeBytes : 0,
      },
    });
  },
);

