CREATE TABLE "agent_image" (
	"id" text NOT NULL,
	"thread_id" text NOT NULL,
	"user_id" text NOT NULL,
	"mime" text NOT NULL,
	"size" integer NOT NULL,
	"source" text NOT NULL,
	"data" "bytea" NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "agent_image_thread_id_id_pk" PRIMARY KEY("thread_id","id")
);
--> statement-breakpoint
CREATE TABLE "agent_message" (
	"thread_id" text NOT NULL,
	"seq" integer NOT NULL,
	"client_msg_id" text NOT NULL,
	"role" text NOT NULL,
	"kind" text DEFAULT 'message' NOT NULL,
	"content" jsonb NOT NULL,
	"incomplete" boolean DEFAULT false NOT NULL,
	"search_text" text DEFAULT '' NOT NULL,
	"model" text,
	"usage" jsonb,
	"run_id" text,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "agent_message_thread_id_seq_pk" PRIMARY KEY("thread_id","seq"),
	CONSTRAINT "agent_message_client_id" UNIQUE("thread_id","client_msg_id")
);
--> statement-breakpoint
CREATE TABLE "agent_run" (
	"id" text PRIMARY KEY NOT NULL,
	"thread_id" text NOT NULL,
	"user_id" text NOT NULL,
	"device_id" text NOT NULL,
	"model" text NOT NULL,
	"started_at" timestamp with time zone DEFAULT now() NOT NULL,
	"ended_at" timestamp with time zone,
	"outcome" text,
	"stats" jsonb
);
--> statement-breakpoint
CREATE TABLE "agent_thread" (
	"id" text PRIMARY KEY NOT NULL,
	"user_id" text NOT NULL,
	"title" text,
	"title_source" text DEFAULT 'auto' NOT NULL,
	"model" text NOT NULL,
	"thinking_level" text DEFAULT 'standard' NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	"archived_at" timestamp with time zone,
	"pinned" boolean DEFAULT false NOT NULL,
	"project_ref" jsonb,
	"version" integer DEFAULT 1 NOT NULL,
	"run_state" text DEFAULT 'idle' NOT NULL,
	"run_id" text,
	"run_device_id" text,
	"run_device_name" text,
	"run_lease_expires_at" timestamp with time zone,
	"pending_tool_use_id" text,
	"last_outcome" text,
	"last_seq" integer DEFAULT 0 NOT NULL,
	"snippet" text,
	"input_tokens" bigint DEFAULT 0 NOT NULL,
	"output_tokens" bigint DEFAULT 0 NOT NULL,
	"cache_read_tokens" bigint DEFAULT 0 NOT NULL,
	"cache_write_tokens" bigint DEFAULT 0 NOT NULL,
	"cost_micro_usd" bigint DEFAULT 0 NOT NULL
);
--> statement-breakpoint
CREATE TABLE "ai_usage" (
	"id" text PRIMARY KEY NOT NULL,
	"ts" timestamp with time zone DEFAULT now() NOT NULL,
	"user_id" text NOT NULL,
	"thread_id" text,
	"run_id" text,
	"operation" text NOT NULL,
	"model" text NOT NULL,
	"upstream_request_id" text,
	"input_tokens" integer DEFAULT 0 NOT NULL,
	"output_tokens" integer DEFAULT 0 NOT NULL,
	"cache_creation_tokens" integer DEFAULT 0 NOT NULL,
	"cache_read_tokens" integer DEFAULT 0 NOT NULL,
	"cost_micro_usd" bigint,
	"price_table_version" text NOT NULL,
	"status" integer NOT NULL,
	"usage_partial" boolean DEFAULT false NOT NULL,
	"stream_complete" boolean DEFAULT false NOT NULL,
	"latency_ms" integer,
	"ttft_ms" integer
);
--> statement-breakpoint
ALTER TABLE "agent_image" ADD CONSTRAINT "agent_image_thread_id_agent_thread_id_fk" FOREIGN KEY ("thread_id") REFERENCES "public"."agent_thread"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "agent_image" ADD CONSTRAINT "agent_image_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "agent_message" ADD CONSTRAINT "agent_message_thread_id_agent_thread_id_fk" FOREIGN KEY ("thread_id") REFERENCES "public"."agent_thread"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "agent_run" ADD CONSTRAINT "agent_run_thread_id_agent_thread_id_fk" FOREIGN KEY ("thread_id") REFERENCES "public"."agent_thread"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "agent_run" ADD CONSTRAINT "agent_run_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "agent_thread" ADD CONSTRAINT "agent_thread_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "ai_usage" ADD CONSTRAINT "ai_usage_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "agent_image_user_idx" ON "agent_image" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "agent_run_thread_idx" ON "agent_run" USING btree ("thread_id");--> statement-breakpoint
CREATE INDEX "agent_thread_user_idx" ON "agent_thread" USING btree ("user_id","updated_at");--> statement-breakpoint
CREATE INDEX "ai_usage_user_idx" ON "ai_usage" USING btree ("user_id","ts");