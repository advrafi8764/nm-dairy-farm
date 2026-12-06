import express from "express";
import helmet from "helmet";
import rateLimit from "express-rate-limit";
import OpenAI from "openai";

const app = express();
app.use(helmet());
app.use(express.json({ limit: "64kb" }));

const port = Number(process.env.PORT || 8080);
const appToken = process.env.APP_ACCESS_TOKEN;

app.use("/api/", rateLimit({ windowMs: 60_000, limit: 20, standardHeaders: true, legacyHeaders: false }));

app.get("/health", (_req, res) => res.json({ ok: true, service: "nm-farm-ai" }));

app.post("/api/farm-analysis", async (req, res) => {
  if (!appToken || !process.env.OPENAI_API_KEY) {
    return res.status(503).json({ error: "AI backend is not configured." });
  }
  const auth = req.headers.authorization || "";
  if (auth !== `Bearer ${appToken}`) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const { reportType, farmSummary, question } = req.body || {};
  const allowed = new Set(["daily", "weekly", "question", "alert"]);
  if (!allowed.has(reportType) || !farmSummary || typeof farmSummary !== "object") {
    return res.status(400).json({ error: "Invalid reportType or farmSummary." });
  }
  if (reportType === "question" && (typeof question !== "string" || question.trim().length < 2 || question.length > 1500)) {
    return res.status(400).json({ error: "A question between 2 and 1500 characters is required." });
  }

  try {
    const openai = new OpenAI({ apiKey: process.env.OPENAI_API_KEY });
    const instructions = [
      "আপনি NM Farm Management-এর খামার-তথ্য বিশ্লেষক। বাংলায় সহজ ও সংক্ষিপ্ত উত্তর দিন।",
      "শুধু দেওয়া তথ্যের ভিত্তিতে বিশ্লেষণ করুন; তথ্য না থাকলে তা স্পষ্ট বলুন, কোনো সংখ্যা বা ঘটনা বানাবেন না।",
      "ওজন, দুধ, খাদ্য, স্বাস্থ্য, প্রজনন এবং আয়-ব্যয়ের প্রবণতা আলাদা করে দেখুন।",
      "সমস্যা, সম্ভাব্য কারণ, করণীয় এবং কোন তথ্য অনুপস্থিত—এই শিরোনামগুলো ব্যবহার করুন।",
      "স্বাস্থ্য বিষয়ে রোগ নির্ণয় বা ওষুধের প্রেসক্রিপশন দেবেন না; জরুরি লক্ষণে পশুচিকিৎসকের পরামর্শ নিতে বলুন।",
      "খাদ্য/রেশন বিষয়ে সুনির্দিষ্ট পুষ্টি-তথ্য অনুপস্থিত থাকলে নিশ্চিত সিদ্ধান্ত দেবেন না।",
      "ব্যক্তিগত বা কর্মচারীর অপ্রয়োজনীয় তথ্য পুনরাবৃত্তি করবেন না।"
    ].join("\\n");

    const input = [
      { role: "user", content: [
        { type: "input_text", text: `বিশ্লেষণের ধরন: ${reportType}\\nখামারের সারাংশ (JSON): ${JSON.stringify(farmSummary)}\\nপ্রশ্ন: ${question || "প্রযোজ্য নয়"}` }
      ]}
    ];

    const result = await openai.responses.create({
      model: process.env.OPENAI_MODEL || "gpt-4.1-mini",
      instructions,
      input,
      max_output_tokens: 1200
    });

    return res.json({ ok: true, reportType, analysis: result.output_text || "বিশ্লেষণ পাওয়া যায়নি।", createdAt: new Date().toISOString() });
  } catch (error) {
    console.error("Farm analysis request failed:", error?.message || error);
    return res.status(502).json({ error: "AI analysis failed. Please retry later." });
  }
});

app.listen(port, () => console.log(`NM Farm AI backend listening on ${port}`));
