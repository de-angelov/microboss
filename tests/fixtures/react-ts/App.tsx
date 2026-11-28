export const greeting: string = "hello";
const message = greeting;
const broken: string = 42;

export function App() {
    return <h1>{message}</h1>;
}
