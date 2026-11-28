import { Component } from '@angular/core';

@Component({
  selector: 'fixture-app',
  standalone: true,
  templateUrl: './app.component.html',
})
export class AppComponent {
  title = 'Angular fixture';
  greeting = 'Hello';
}
