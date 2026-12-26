import { Container, getContainer } from "@cloudflare/containers";

export class RServer extends Container {
  defaultPort = 8080;
  sleepAfter = "5m";
  envVars = { SERVE: this.env.SERVE };
}

// One container answers everyone, so that a Shiny session stays with its R.
export default {
  fetch: (request, env) => getContainer(env.R_SERVER).fetch(request),
};
