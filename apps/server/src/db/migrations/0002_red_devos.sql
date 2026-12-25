CREATE TYPE "public"."approval_reason" AS ENUM('highRisk', 'overSpendLimit', 'contract');--> statement-breakpoint
ALTER TABLE "approval_requests" ADD COLUMN "approval_reason" "approval_reason";