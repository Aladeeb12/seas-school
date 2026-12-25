import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const allowedRoles = new Set([
  "institution_admin",
  "school_admin",
  "registrar",
  "teacher",
  "finance",
  "exam_officer",
  "student",
  "guardian",
]);

function respond(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return respond(405, { error: "METHOD_NOT_ALLOWED" });
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return respond(401, { error: "AUTHENTICATION_REQUIRED" });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return respond(500, { error: "INVITATION_SERVICE_NOT_CONFIGURED" });
  }

  const callerClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: authData, error: authError } = await callerClient.auth.getUser();
  if (authError || !authData.user) {
    return respond(401, { error: "INVALID_SESSION" });
  }

  let input: Record<string, unknown>;
  try {
    input = await request.json();
  } catch {
    return respond(400, { error: "INVALID_JSON" });
  }

  const institutionId = typeof input.institution_id === "string"
    ? input.institution_id
    : "";
  const email = typeof input.email === "string"
    ? input.email.trim().toLowerCase()
    : "";
  const fullName = typeof input.full_name === "string"
    ? input.full_name.trim()
    : "";
  const role = typeof input.role === "string" ? input.role : "";

  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(institutionId)) {
    return respond(400, { error: "INVALID_INSTITUTION_ID" });
  }
  if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return respond(400, { error: "INVALID_EMAIL" });
  }
  if (fullName.length < 2 || fullName.length > 160) {
    return respond(400, { error: "INVALID_FULL_NAME" });
  }
  if (!allowedRoles.has(role)) {
    return respond(400, { error: "INVALID_ROLE" });
  }

  const { data: manager, error: managerError } = await callerClient
    .from("institution_memberships")
    .select("id")
    .eq("institution_id", institutionId)
    .eq("user_id", authData.user.id)
    .eq("role", "institution_admin")
    .eq("status", "active")
    .maybeSingle();

  if (managerError || !manager) {
    return respond(403, { error: "INSTITUTION_ADMIN_REQUIRED" });
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const redirectTo = Deno.env.get("AUTH_INVITE_REDIRECT_URL");
  const invitationOptions = {
    data: { full_name: fullName },
    ...(redirectTo ? { redirectTo } : {}),
  };
  const { data: invitation, error: inviteError } = await adminClient.auth.admin
    .inviteUserByEmail(email, invitationOptions);

  if (inviteError || !invitation.user) {
    return respond(409, {
      error: "INVITATION_FAILED",
      message: "تعذر إرسال الدعوة. قد يكون البريد مسجلاً مسبقاً أو إعداد البريد غير مكتمل.",
    });
  }

  const invitedUser = invitation.user;
  const { error: membershipError } = await adminClient
    .from("institution_memberships")
    .insert({
      institution_id: institutionId,
      user_id: invitedUser.id,
      role,
      scope_type: "institution",
      scope_id: null,
      status: "active",
      permissions: {},
    });

  if (membershipError) {
    await adminClient.auth.admin.deleteUser(invitedUser.id);
    return respond(409, {
      error: "MEMBERSHIP_CREATE_FAILED",
      message: "لم تكتمل إضافة العضوية، وتم إلغاء حساب الدعوة الذي أُنشئ لهذه العملية.",
    });
  }

  if (role === "teacher") {
    const { error: teacherError } = await adminClient
      .from("teacher_profiles")
      .insert({
        institution_id: institutionId,
        user_id: invitedUser.id,
        full_name: fullName,
        status: "active",
      });
    if (teacherError) {
      await adminClient
        .from("institution_memberships")
        .delete()
        .eq("institution_id", institutionId)
        .eq("user_id", invitedUser.id)
        .eq("role", "teacher");
      await adminClient.auth.admin.deleteUser(invitedUser.id);
      return respond(409, {
        error: "TEACHER_PROFILE_CREATE_FAILED",
        message: "تم التراجع عن الدعوة لأن ملف المعلم لم يُنشأ بصورة صحيحة.",
      });
    }
  }

  return respond(201, {
    user_id: invitedUser.id,
    email,
    full_name: fullName,
    role,
    status: "active",
  });
});
