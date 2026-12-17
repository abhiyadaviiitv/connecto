type Environment = { NODE_ENV?: string; CONNECTO_DEPLOYMENT?: string };

export function allowsTestFinance(databaseName: string, env: Environment = process.env) {
  return (env.NODE_ENV === "development" && databaseName === "connecto_dev") ||
    (env.NODE_ENV === "production" && env.CONNECTO_DEPLOYMENT === "staging" && databaseName === "connecto_staging");
}
