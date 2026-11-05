-- Chat sessions: each customer can have one open session at a time
CREATE TABLE public.chat_sessions (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID NOT NULL,
  status TEXT NOT NULL DEFAULT 'open', -- 'open' or 'closed'
  customer_name TEXT,
  last_message_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  closed_at TIMESTAMP WITH TIME ZONE,
  updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

-- Only one open session per user
CREATE UNIQUE INDEX chat_sessions_one_open_per_user
  ON public.chat_sessions(user_id) WHERE status = 'open';

CREATE INDEX chat_sessions_status_idx ON public.chat_sessions(status, last_message_at DESC);

ALTER TABLE public.chat_sessions ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users view own sessions"
  ON public.chat_sessions FOR SELECT
  USING (auth.uid() = user_id);

CREATE POLICY "Users create own sessions"
  ON public.chat_sessions FOR INSERT
  WITH CHECK (auth.uid() = user_id AND status = 'open');

CREATE POLICY "Admins view all sessions"
  ON public.chat_sessions FOR SELECT
  USING (has_role(auth.uid(), 'admin'::app_role));

CREATE POLICY "Admins update sessions"
  ON public.chat_sessions FOR UPDATE
  USING (has_role(auth.uid(), 'admin'::app_role));

CREATE POLICY "Admins delete sessions"
  ON public.chat_sessions FOR DELETE
  USING (has_role(auth.uid(), 'admin'::app_role));

-- Chat messages
CREATE TABLE public.chat_messages (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  session_id UUID NOT NULL REFERENCES public.chat_sessions(id) ON DELETE CASCADE,
  sender_role TEXT NOT NULL, -- 'customer' or 'admin'
  sender_user_id UUID NOT NULL,
  message TEXT NOT NULL,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

CREATE INDEX chat_messages_session_idx ON public.chat_messages(session_id, created_at);

ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;

-- Users can view messages of their own sessions
CREATE POLICY "Users view own session messages"
  ON public.chat_messages FOR SELECT
  USING (EXISTS (
    SELECT 1 FROM public.chat_sessions s
    WHERE s.id = session_id AND s.user_id = auth.uid()
  ));

-- Customers can only insert into their OPEN session
CREATE POLICY "Customers insert into own open session"
  ON public.chat_messages FOR INSERT
  WITH CHECK (
    sender_role = 'customer'
    AND auth.uid() = sender_user_id
    AND EXISTS (
      SELECT 1 FROM public.chat_sessions s
      WHERE s.id = session_id
        AND s.user_id = auth.uid()
        AND s.status = 'open'
    )
  );

-- Admins can view all messages
CREATE POLICY "Admins view all messages"
  ON public.chat_messages FOR SELECT
  USING (has_role(auth.uid(), 'admin'::app_role));

-- Admins can insert messages (replies) into any open session
CREATE POLICY "Admins insert messages"
  ON public.chat_messages FOR INSERT
  WITH CHECK (
    has_role(auth.uid(), 'admin'::app_role)
    AND sender_role = 'admin'
    AND auth.uid() = sender_user_id
    AND EXISTS (
      SELECT 1 FROM public.chat_sessions s
      WHERE s.id = session_id AND s.status = 'open'
    )
  );

-- Trigger: update session.last_message_at on new message
CREATE OR REPLACE FUNCTION public.touch_chat_session()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_session RECORD;
  v_admin RECORD;
BEGIN
  UPDATE public.chat_sessions
    SET last_message_at = now(), updated_at = now()
  WHERE id = NEW.session_id
  RETURNING * INTO v_session;

  -- Notify the other party
  IF NEW.sender_role = 'customer' THEN
    -- Notify all admins
    FOR v_admin IN SELECT user_id FROM public.user_roles WHERE role = 'admin'::app_role LOOP
      INSERT INTO public.notifications (user_id, type, title, message, link, metadata)
      VALUES (
        v_admin.user_id,
        'chat_message',
        'New customer message',
        COALESCE(v_session.customer_name, 'Customer') || ': ' || left(NEW.message, 80),
        '/admin?tab=support',
        jsonb_build_object('session_id', NEW.session_id)
      );
    END LOOP;
  ELSE
    -- Notify customer
    INSERT INTO public.notifications (user_id, type, title, message, link, metadata)
    VALUES (
      v_session.user_id,
      'chat_reply',
      'Jhakkas Team replied',
      left(NEW.message, 100),
      '/chat',
      jsonb_build_object('session_id', NEW.session_id)
    );
  END IF;

  RETURN NEW;
END;
$$;

CREATE TRIGGER chat_messages_touch_session
  AFTER INSERT ON public.chat_messages
  FOR EACH ROW EXECUTE FUNCTION public.touch_chat_session();

-- Trigger to set closed_at when status flips
CREATE OR REPLACE FUNCTION public.set_chat_closed_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF NEW.status = 'closed' AND OLD.status <> 'closed' THEN
    NEW.closed_at = now();
  END IF;
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

CREATE TRIGGER chat_sessions_set_closed
  BEFORE UPDATE ON public.chat_sessions
  FOR EACH ROW EXECUTE FUNCTION public.set_chat_closed_at();

-- Enable realtime
ALTER TABLE public.chat_sessions REPLICA IDENTITY FULL;
ALTER TABLE public.chat_messages REPLICA IDENTITY FULL;
ALTER PUBLICATION supabase_realtime ADD TABLE public.chat_sessions;
ALTER PUBLICATION supabase_realtime ADD TABLE public.chat_messages;