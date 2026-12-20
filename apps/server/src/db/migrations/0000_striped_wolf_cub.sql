CREATE TYPE "public"."account_status" AS ENUM('active', 'deactivated', 'deleted');--> statement-breakpoint
CREATE TYPE "public"."action_category" AS ENUM('messaging', 'scheduling', 'dataSharing', 'purchases');--> statement-breakpoint
CREATE TYPE "public"."action_log_outcome" AS ENUM('completed', 'denied', 'failed', 'approvalRequired', 'undone', 'undoUnavailable', 'recorded');--> statement-breakpoint
CREATE TYPE "public"."actor_kind" AS ENUM('personalAgent', 'owner', 'system', 'support');--> statement-breakpoint
CREATE TYPE "public"."approval_action_type" AS ENUM('email', 'calendar', 'purchase', 'contract', 'other');--> statement-breakpoint
CREATE TYPE "public"."approval_status" AS ENUM('pending', 'approved', 'denied');--> statement-breakpoint
CREATE TYPE "public"."confirmed_memory_status" AS ENUM('active', 'deleted');--> statement-breakpoint
CREATE TYPE "public"."connected_account_status" AS ENUM('connected', 'revoked', 'expired');--> statement-breakpoint
CREATE TYPE "public"."connected_action_status" AS ENUM('proposed', 'executed', 'failed', 'denied', 'unknown');--> statement-breakpoint
CREATE TYPE "public"."connected_action_type" AS ENUM('emailSend', 'calendarCreate', 'calendarUpdate', 'purchase', 'other');--> statement-breakpoint
CREATE TYPE "public"."connected_provider" AS ENUM('google', 'microsoft');--> statement-breakpoint
CREATE TYPE "public"."consent_status" AS ENUM('pending', 'consented', 'declined', 'withdrawn');--> statement-breakpoint
CREATE TYPE "public"."control_mode" AS ENUM('agentActive', 'ownerTakeover');--> statement-breakpoint
CREATE TYPE "public"."friend_thread_status" AS ENUM('pending', 'active', 'closed');--> statement-breakpoint
CREATE TYPE "public"."friendship_status" AS ENUM('pending', 'active', 'blocked', 'withdrawn');--> statement-breakpoint
CREATE TYPE "public"."joining_status" AS ENUM('invited', 'confirmed', 'declined', 'left', 'blocked');--> statement-breakpoint
CREATE TYPE "public"."negotiation_status" AS ENUM('proposed', 'confirmed', 'needsApproval', 'blocked');--> statement-breakpoint
CREATE TYPE "public"."owner_session_status" AS ENUM('active', 'closed');--> statement-breakpoint
CREATE TYPE "public"."personal_agent_status" AS ENUM('active', 'paused', 'suspended');--> statement-breakpoint
CREATE TYPE "public"."policy_effect" AS ENUM('allow', 'deny', 'approvalRequired');--> statement-breakpoint
CREATE TYPE "public"."safety_reason_code" AS ENUM('impersonation', 'unwantedContact', 'harmfulContent', 'spam', 'other');--> statement-breakpoint
CREATE TYPE "public"."safety_report_status" AS ENUM('open', 'actioned', 'dismissed');--> statement-breakpoint
CREATE TYPE "public"."scope_type" AS ENUM('friend', 'friendGroup', 'allFriends');--> statement-breakpoint
CREATE TYPE "public"."sender_kind" AS ENUM('owner', 'personalAgent');--> statement-breakpoint
CREATE TYPE "public"."undo_status" AS ENUM('notApplicable', 'available', 'undone', 'unavailable', 'failed');--> statement-breakpoint
CREATE TABLE "accounts" (
	"id" text PRIMARY KEY NOT NULL,
	"external_subject_id" text NOT NULL,
	"email" text NOT NULL,
	"display_name" varchar(100) NOT NULL,
	"status" "account_status" NOT NULL,
	"locale" varchar(20) NOT NULL,
	"spend_limit_minor" integer,
	"spend_currency" varchar(3),
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "accounts_external_subject_id_unique" UNIQUE("external_subject_id"),
	CONSTRAINT "accounts_email_unique" UNIQUE("email")
);
--> statement-breakpoint
CREATE TABLE "action_log_entries" (
	"id" text PRIMARY KEY NOT NULL,
	"account_id" text NOT NULL,
	"personal_agent_id" text,
	"actor_kind" "actor_kind" NOT NULL,
	"owner_session_id" text,
	"friend_thread_id" text,
	"approval_request_id" text,
	"connected_action_id" text,
	"summary" varchar(2000) NOT NULL,
	"outcome" "action_log_outcome" NOT NULL,
	"undo_status" "undo_status" NOT NULL,
	"related_entry_id" text,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "approval_requests" (
	"id" text PRIMARY KEY NOT NULL,
	"account_id" text NOT NULL,
	"personal_agent_id" text NOT NULL,
	"owner_session_id" text,
	"friend_thread_id" text,
	"action_category" "action_category" NOT NULL,
	"action_type" "approval_action_type" NOT NULL,
	"action_summary" varchar(1000) NOT NULL,
	"counterparty_label" varchar(200) NOT NULL,
	"amount_minor" integer,
	"amount_currency" varchar(3),
	"status" "approval_status" NOT NULL,
	"decided_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "confirmed_memories" (
	"id" text PRIMARY KEY NOT NULL,
	"account_id" text NOT NULL,
	"personal_agent_id" text NOT NULL,
	"source_owner_session_id" text,
	"label" varchar(100) NOT NULL,
	"detail_text" varchar(5000) NOT NULL,
	"status" "confirmed_memory_status" NOT NULL,
	"confirmed_at" timestamp with time zone DEFAULT now() NOT NULL,
	"deleted_at" timestamp with time zone,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "connected_accounts" (
	"id" text PRIMARY KEY NOT NULL,
	"account_id" text NOT NULL,
	"provider" "connected_provider" NOT NULL,
	"provider_account_label" varchar(200) NOT NULL,
	"external_account_id" text NOT NULL,
	"secret_reference" text NOT NULL,
	"status" "connected_account_status" NOT NULL,
	"connected_at" timestamp with time zone DEFAULT now() NOT NULL,
	"revoked_at" timestamp with time zone,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "connected_actions" (
	"id" text PRIMARY KEY NOT NULL,
	"connected_account_id" text NOT NULL,
	"approval_request_id" text,
	"personal_agent_id" text NOT NULL,
	"action_type" "connected_action_type" NOT NULL,
	"target_summary" varchar(1000) NOT NULL,
	"amount_minor" integer,
	"amount_currency" varchar(3),
	"idempotency_key" varchar(128) NOT NULL,
	"status" "connected_action_status" NOT NULL,
	"result_summary" varchar(2000),
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"completed_at" timestamp with time zone,
	CONSTRAINT "connected_actions_idempotency_key_unique" UNIQUE("idempotency_key")
);
--> statement-breakpoint
CREATE TABLE "friend_group_members" (
	"id" text PRIMARY KEY NOT NULL,
	"friend_group_id" text NOT NULL,
	"member_account_id" text NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "friend_group_members_group_member_unique" UNIQUE("friend_group_id","member_account_id")
);
--> statement-breakpoint
CREATE TABLE "friend_groups" (
	"id" text PRIMARY KEY NOT NULL,
	"owner_account_id" text NOT NULL,
	"name" varchar(50) NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "friend_threads" (
	"id" text PRIMARY KEY NOT NULL,
	"purpose" varchar(500) NOT NULL,
	"status" "friend_thread_status" NOT NULL,
	"negotiation_status" "negotiation_status" NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "friendships" (
	"id" text PRIMARY KEY NOT NULL,
	"account_a_id" text NOT NULL,
	"account_b_id" text NOT NULL,
	"account_a_consent_status" "consent_status" NOT NULL,
	"account_b_consent_status" "consent_status" NOT NULL,
	"blocked_by_account_id" text,
	"status" "friendship_status" NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "model_usage_records" (
	"id" text PRIMARY KEY NOT NULL,
	"feature_id" varchar(8) NOT NULL,
	"account_id" text,
	"personal_agent_id" text,
	"owner_session_id" text,
	"friend_thread_id" text,
	"provider" varchar(100) NOT NULL,
	"model_version" varchar(100) NOT NULL,
	"input_tokens" integer NOT NULL,
	"output_tokens" integer NOT NULL,
	"cost_minor" integer NOT NULL,
	"cost_currency" varchar(3) NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "owner_sessions" (
	"id" text PRIMARY KEY NOT NULL,
	"account_id" text NOT NULL,
	"personal_agent_id" text NOT NULL,
	"status" "owner_session_status" NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "personal_agents" (
	"id" text PRIMARY KEY NOT NULL,
	"account_id" text NOT NULL,
	"status" "personal_agent_status" NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "personal_agents_account_id_unique" UNIQUE("account_id")
);
--> statement-breakpoint
CREATE TABLE "policy_rules" (
	"id" text PRIMARY KEY NOT NULL,
	"account_id" text NOT NULL,
	"personal_agent_id" text NOT NULL,
	"action_category" "action_category" NOT NULL,
	"scope_type" "scope_type" NOT NULL,
	"scope_account_id" text,
	"scope_friend_group_id" text,
	"effect" "policy_effect" NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "response_designs" (
	"id" text PRIMARY KEY NOT NULL,
	"account_id" text NOT NULL,
	"personal_agent_id" text NOT NULL,
	"instruction_text" varchar(2000) NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "response_designs_personal_agent_id_unique" UNIQUE("personal_agent_id")
);
--> statement-breakpoint
CREATE TABLE "safety_reports" (
	"id" text PRIMARY KEY NOT NULL,
	"reporter_account_id" text NOT NULL,
	"reported_account_id" text,
	"reported_personal_agent_id" text,
	"reported_friend_thread_id" text,
	"reported_thread_message_id" text,
	"reason_code" "safety_reason_code",
	"description_text" varchar(2000),
	"status" "safety_report_status" NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"closed_at" timestamp with time zone
);
--> statement-breakpoint
CREATE TABLE "session_messages" (
	"id" text PRIMARY KEY NOT NULL,
	"owner_session_id" text NOT NULL,
	"sender_kind" "sender_kind" NOT NULL,
	"sender_account_id" text NOT NULL,
	"sender_personal_agent_id" text,
	"body" varchar(10000) NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "thread_messages" (
	"id" text PRIMARY KEY NOT NULL,
	"friend_thread_id" text NOT NULL,
	"sender_kind" "sender_kind" NOT NULL,
	"sender_account_id" text NOT NULL,
	"sender_personal_agent_id" text,
	"body" varchar(10000) NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "thread_participants" (
	"id" text PRIMARY KEY NOT NULL,
	"friend_thread_id" text NOT NULL,
	"account_id" text NOT NULL,
	"personal_agent_id" text NOT NULL,
	"joining_status" "joining_status" NOT NULL,
	"control_mode" "control_mode" NOT NULL,
	"confirmed_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "thread_participants_thread_agent_unique" UNIQUE("friend_thread_id","personal_agent_id")
);
--> statement-breakpoint
ALTER TABLE "action_log_entries" ADD CONSTRAINT "action_log_entries_account_id_accounts_id_fk" FOREIGN KEY ("account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "action_log_entries" ADD CONSTRAINT "action_log_entries_personal_agent_id_personal_agents_id_fk" FOREIGN KEY ("personal_agent_id") REFERENCES "public"."personal_agents"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "action_log_entries" ADD CONSTRAINT "action_log_entries_owner_session_id_owner_sessions_id_fk" FOREIGN KEY ("owner_session_id") REFERENCES "public"."owner_sessions"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "action_log_entries" ADD CONSTRAINT "action_log_entries_friend_thread_id_friend_threads_id_fk" FOREIGN KEY ("friend_thread_id") REFERENCES "public"."friend_threads"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "action_log_entries" ADD CONSTRAINT "action_log_entries_approval_request_id_approval_requests_id_fk" FOREIGN KEY ("approval_request_id") REFERENCES "public"."approval_requests"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "action_log_entries" ADD CONSTRAINT "action_log_entries_connected_action_id_connected_actions_id_fk" FOREIGN KEY ("connected_action_id") REFERENCES "public"."connected_actions"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "action_log_entries" ADD CONSTRAINT "action_log_entries_related_entry_id_action_log_entries_id_fk" FOREIGN KEY ("related_entry_id") REFERENCES "public"."action_log_entries"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "approval_requests" ADD CONSTRAINT "approval_requests_account_id_accounts_id_fk" FOREIGN KEY ("account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "approval_requests" ADD CONSTRAINT "approval_requests_personal_agent_id_personal_agents_id_fk" FOREIGN KEY ("personal_agent_id") REFERENCES "public"."personal_agents"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "approval_requests" ADD CONSTRAINT "approval_requests_owner_session_id_owner_sessions_id_fk" FOREIGN KEY ("owner_session_id") REFERENCES "public"."owner_sessions"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "approval_requests" ADD CONSTRAINT "approval_requests_friend_thread_id_friend_threads_id_fk" FOREIGN KEY ("friend_thread_id") REFERENCES "public"."friend_threads"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "confirmed_memories" ADD CONSTRAINT "confirmed_memories_account_id_accounts_id_fk" FOREIGN KEY ("account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "confirmed_memories" ADD CONSTRAINT "confirmed_memories_personal_agent_id_personal_agents_id_fk" FOREIGN KEY ("personal_agent_id") REFERENCES "public"."personal_agents"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "confirmed_memories" ADD CONSTRAINT "confirmed_memories_source_owner_session_id_owner_sessions_id_fk" FOREIGN KEY ("source_owner_session_id") REFERENCES "public"."owner_sessions"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "connected_accounts" ADD CONSTRAINT "connected_accounts_account_id_accounts_id_fk" FOREIGN KEY ("account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "connected_actions" ADD CONSTRAINT "connected_actions_connected_account_id_connected_accounts_id_fk" FOREIGN KEY ("connected_account_id") REFERENCES "public"."connected_accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "connected_actions" ADD CONSTRAINT "connected_actions_approval_request_id_approval_requests_id_fk" FOREIGN KEY ("approval_request_id") REFERENCES "public"."approval_requests"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "connected_actions" ADD CONSTRAINT "connected_actions_personal_agent_id_personal_agents_id_fk" FOREIGN KEY ("personal_agent_id") REFERENCES "public"."personal_agents"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "friend_group_members" ADD CONSTRAINT "friend_group_members_friend_group_id_friend_groups_id_fk" FOREIGN KEY ("friend_group_id") REFERENCES "public"."friend_groups"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "friend_group_members" ADD CONSTRAINT "friend_group_members_member_account_id_accounts_id_fk" FOREIGN KEY ("member_account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "friend_groups" ADD CONSTRAINT "friend_groups_owner_account_id_accounts_id_fk" FOREIGN KEY ("owner_account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "friendships" ADD CONSTRAINT "friendships_account_a_id_accounts_id_fk" FOREIGN KEY ("account_a_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "friendships" ADD CONSTRAINT "friendships_account_b_id_accounts_id_fk" FOREIGN KEY ("account_b_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "friendships" ADD CONSTRAINT "friendships_blocked_by_account_id_accounts_id_fk" FOREIGN KEY ("blocked_by_account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "model_usage_records" ADD CONSTRAINT "model_usage_records_account_id_accounts_id_fk" FOREIGN KEY ("account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "model_usage_records" ADD CONSTRAINT "model_usage_records_personal_agent_id_personal_agents_id_fk" FOREIGN KEY ("personal_agent_id") REFERENCES "public"."personal_agents"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "model_usage_records" ADD CONSTRAINT "model_usage_records_owner_session_id_owner_sessions_id_fk" FOREIGN KEY ("owner_session_id") REFERENCES "public"."owner_sessions"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "model_usage_records" ADD CONSTRAINT "model_usage_records_friend_thread_id_friend_threads_id_fk" FOREIGN KEY ("friend_thread_id") REFERENCES "public"."friend_threads"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "owner_sessions" ADD CONSTRAINT "owner_sessions_account_id_accounts_id_fk" FOREIGN KEY ("account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "owner_sessions" ADD CONSTRAINT "owner_sessions_personal_agent_id_personal_agents_id_fk" FOREIGN KEY ("personal_agent_id") REFERENCES "public"."personal_agents"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "personal_agents" ADD CONSTRAINT "personal_agents_account_id_accounts_id_fk" FOREIGN KEY ("account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "policy_rules" ADD CONSTRAINT "policy_rules_account_id_accounts_id_fk" FOREIGN KEY ("account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "policy_rules" ADD CONSTRAINT "policy_rules_personal_agent_id_personal_agents_id_fk" FOREIGN KEY ("personal_agent_id") REFERENCES "public"."personal_agents"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "policy_rules" ADD CONSTRAINT "policy_rules_scope_account_id_accounts_id_fk" FOREIGN KEY ("scope_account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "policy_rules" ADD CONSTRAINT "policy_rules_scope_friend_group_id_friend_groups_id_fk" FOREIGN KEY ("scope_friend_group_id") REFERENCES "public"."friend_groups"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "response_designs" ADD CONSTRAINT "response_designs_account_id_accounts_id_fk" FOREIGN KEY ("account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "response_designs" ADD CONSTRAINT "response_designs_personal_agent_id_personal_agents_id_fk" FOREIGN KEY ("personal_agent_id") REFERENCES "public"."personal_agents"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "safety_reports" ADD CONSTRAINT "safety_reports_reporter_account_id_accounts_id_fk" FOREIGN KEY ("reporter_account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "safety_reports" ADD CONSTRAINT "safety_reports_reported_account_id_accounts_id_fk" FOREIGN KEY ("reported_account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "safety_reports" ADD CONSTRAINT "safety_reports_reported_personal_agent_id_personal_agents_id_fk" FOREIGN KEY ("reported_personal_agent_id") REFERENCES "public"."personal_agents"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "safety_reports" ADD CONSTRAINT "safety_reports_reported_friend_thread_id_friend_threads_id_fk" FOREIGN KEY ("reported_friend_thread_id") REFERENCES "public"."friend_threads"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "safety_reports" ADD CONSTRAINT "safety_reports_reported_thread_message_id_thread_messages_id_fk" FOREIGN KEY ("reported_thread_message_id") REFERENCES "public"."thread_messages"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "session_messages" ADD CONSTRAINT "session_messages_owner_session_id_owner_sessions_id_fk" FOREIGN KEY ("owner_session_id") REFERENCES "public"."owner_sessions"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "session_messages" ADD CONSTRAINT "session_messages_sender_account_id_accounts_id_fk" FOREIGN KEY ("sender_account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "session_messages" ADD CONSTRAINT "session_messages_sender_personal_agent_id_personal_agents_id_fk" FOREIGN KEY ("sender_personal_agent_id") REFERENCES "public"."personal_agents"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "thread_messages" ADD CONSTRAINT "thread_messages_friend_thread_id_friend_threads_id_fk" FOREIGN KEY ("friend_thread_id") REFERENCES "public"."friend_threads"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "thread_messages" ADD CONSTRAINT "thread_messages_sender_account_id_accounts_id_fk" FOREIGN KEY ("sender_account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "thread_messages" ADD CONSTRAINT "thread_messages_sender_personal_agent_id_personal_agents_id_fk" FOREIGN KEY ("sender_personal_agent_id") REFERENCES "public"."personal_agents"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "thread_participants" ADD CONSTRAINT "thread_participants_friend_thread_id_friend_threads_id_fk" FOREIGN KEY ("friend_thread_id") REFERENCES "public"."friend_threads"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "thread_participants" ADD CONSTRAINT "thread_participants_account_id_accounts_id_fk" FOREIGN KEY ("account_id") REFERENCES "public"."accounts"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "thread_participants" ADD CONSTRAINT "thread_participants_personal_agent_id_personal_agents_id_fk" FOREIGN KEY ("personal_agent_id") REFERENCES "public"."personal_agents"("id") ON DELETE no action ON UPDATE no action;